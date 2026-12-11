// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import Foundation
import NIOCore
import NIOFileSystem
import NIOPosix
import Tailcat

#if canImport(Darwin)
	import Darwin
#elseif canImport(Glibc)
	import Glibc
#elseif canImport(Musl)
	import Musl
#elseif canImport(Android)
	import Android
#endif

enum StandardError {
	static func print(_ line: String) {
		try? FileHandle.standardError.write(contentsOf: Data((line + "\n").utf8))
	}
}

/// Loads the identity at `path`, creating and saving a new one if the file
/// does not exist; without a path, a fresh identity for this run.
func loadIdentity(_ path: String?) async throws -> Identity {
	guard let path else { return Identity() }
	do throws(TailcatError) {
		return try await Identity(contentsOfFile: path)
	} catch .identityNotFound {
		let identity = Identity()
		try await identity.write(toFile: path)
		return identity
	}
}

/// Standard input as it arrives, without blocking a concurrency-pool thread.
/// Pipes, terminals and sockets are read by an NIO pipe channel, whose
/// backpressure stops reading while `body` is busy. Regular files and devices
/// that epoll or kqueue cannot watch (`/dev/null`) are read on NIO's blocking
/// I/O pool instead, as Go reads them.
enum StandardInput {
	static func forEachChunk(_ body: ([UInt8]) async throws -> Void) async throws {
		try await StandardStream.withStatusRestored(STDIN_FILENO) {
			if let reader = try await StandardStream.inputChannel() {
				try await reader.executeThenClose { inbound, _ in
					for try await buffer in inbound { try await body(Array(buffer: buffer)) }
				}
				return
			}
			let file = try StandardStream.fileHandle(STDIN_FILENO)
			defer { StandardStream.release(file) }
			while true {
				let buffer = try await StandardStream.fileIO.read(
					fileHandle: file,
					byteCount: 64 * 1024,
					allocator: ByteBufferAllocator()
				)
				if buffer.readableBytes == 0 { return }
				try await body(Array(buffer: buffer))
			}
		}
	}
}

/// Standard output for one scope, through an NIO pipe channel or, for a
/// regular file, NIO's blocking I/O pool. Each write returns once its bytes
/// are written, so a slow reader slows the tunnel and nothing is lost at exit.
enum StandardOutput {
	static func withWriter<R>(_ body: (Writer) async throws -> R) async throws -> R {
		try await StandardStream.withStatusRestored(STDOUT_FILENO) {
			if let channel = try await StandardStream.outputChannel() {
				// Closing only releases the duplicate; every write has completed.
				defer { channel.close(promise: nil) }
				return try await body(.channel(channel))
			}
			let file = try StandardStream.fileHandle(STDOUT_FILENO)
			defer { StandardStream.release(file) }
			return try await body(.file(file))
		}
	}

	enum Writer {
		case channel(any Channel)
		case file(NIOFileHandle)

		func write(_ bytes: [UInt8]) async throws {
			switch self {
			case .channel(let channel):
				try await channel.writeAndFlush(ByteBuffer(bytes: bytes)).getAbandoningOnCancel()
			case .file(let file):
				try await StandardStream.fileIO.write(fileHandle: file, buffer: ByteBuffer(bytes: bytes))
			}
		}
	}
}

private enum StandardStream {
	static let fileIO = NonBlockingFileIO(threadPool: .singleton)

	struct Failure: Error, CustomStringConvertible {
		let description: String
	}

	/// NIO makes its descriptor non-blocking, a flag the duplicate shares with
	/// the original and, for a terminal, with the shell; put it back afterwards.
	static func withStatusRestored<R>(_ descriptor: CInt, _ body: () async throws -> R) async throws -> R {
		let flags = fcntl(descriptor, F_GETFL)
		defer { if flags >= 0 { _ = fcntl(descriptor, F_SETFL, flags) } }
		return try await body()
	}

	/// Standard input's pipe channel. The async wrapper is installed before
	/// registration, when NIO starts reading; bytes read earlier would be lost.
	static func inputChannel() async throws -> NIOAsyncChannel<ByteBuffer, Never>? {
		try await pipeChannel(STDIN_FILENO) { duplicate in
			let bootstrap = NIOPipeBootstrap(group: MultiThreadedEventLoopGroup.singleton)
			return try await bootstrap.takingOwnershipOfDescriptor(input: duplicate) { channel in
				channel.eventLoop.makeCompletedFuture {
					try NIOAsyncChannel<ByteBuffer, Never>(wrappingChannelSynchronously: channel)
				}
			}
		}
	}

	static func outputChannel() async throws -> (any Channel)? {
		try await pipeChannel(STDOUT_FILENO) { duplicate in
			let bootstrap = NIOPipeBootstrap(group: MultiThreadedEventLoopGroup.singleton)
			return try await bootstrap.takingOwnershipOfDescriptor(output: duplicate).getAbandoningOnCancel()
		}
	}

	/// A pipe channel that owns a duplicate of `descriptor`, or nil for a
	/// descriptor NIO cannot watch: regular files, directories and devices other
	/// than terminals (`/dev/null`). NIO refuses the first two itself; epoll or
	/// kqueue refuses the others at registration, which NIO treats as fatal, so
	/// they are recognized first.
	private static func pipeChannel<C>(
		_ descriptor: CInt,
		_ open: (CInt) async throws -> C
	) async throws -> C? {
		guard try await isPollable(descriptor) else { return nil }
		let duplicate = try self.duplicate(descriptor)
		do {
			return try await open(duplicate)
		} catch ChannelError.operationUnsupported {
			// NIO declined the descriptor before taking it.
			_ = close(duplicate)
			return nil
		}
	}

	private static func isPollable(_ descriptor: CInt) async throws -> Bool {
		guard let info = try await FileSystem.shared.info(forFileAt: FilePath("/dev/fd/\(descriptor)")) else {
			throw Failure(description: "standard stream \(descriptor) is closed")
		}
		switch info.type {
		case .fifo, .socket: return true
		case .character: return isatty(descriptor) == 1
		default: return false
		}
	}

	static func fileHandle(_ descriptor: CInt) throws -> NIOFileHandle {
		try NIOFileHandle(_deprecatedTakingOwnershipOfDescriptor: duplicate(descriptor))
	}

	static func release(_ file: NIOFileHandle) {
		// Only the duplicate closes; the original descriptor stays open.
		try? file.close()
	}

	private static func duplicate(_ descriptor: CInt) throws -> CInt {
		let duplicate = dup(descriptor)
		guard duplicate >= 0 else { throw Failure(description: "dup \(descriptor): errno \(errno)") }
		return duplicate
	}
}
