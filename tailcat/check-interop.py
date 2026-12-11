#!/usr/bin/env python3
"""Check tailcat-pipe against a built, reviewed Go Tailcat executable."""

import argparse
import os
from pathlib import Path
import re
import subprocess
import tempfile
import time


def exchange(server, client, expected_address, directory, environment):
    payload = bytes(range(256)) * 4096
    output = directory / 'payload'
    log = directory / 'server.log'
    with output.open('wb') as stdout, log.open('wb') as stderr:
        process = subprocess.Popen(server, stdin=subprocess.DEVNULL, stdout=stdout, stderr=stderr, env=environment)
        try:
            deadline = time.monotonic() + 45
            while True:
                match = re.search(r'(?:tailcat-pipe connect |Server listening with new address: )(\S+)',
                                  log.read_text(errors='replace'))
                if match:
                    break
                if process.poll() is not None or time.monotonic() >= deadline:
                    raise RuntimeError('server did not publish an address')
                time.sleep(0.05)
            address = match[1]
            if expected_address is not None and address != expected_address:
                raise RuntimeError('server address changed after restarting with the same identity')
            try:
                result = subprocess.run([*client, address], input=payload, timeout=45, env=environment)
            except subprocess.TimeoutExpired:
                raise RuntimeError('client did not exit after EOF') from None
            if result.returncode != 0:
                raise RuntimeError(f'client exited with status {result.returncode}')
            if process.wait(timeout=15) != 0:
                raise RuntimeError('server failed after the client finished')
            if output.read_bytes() != payload:
                raise RuntimeError('received payload differs from the input')
            print(f'{Path(client[0]).name} -> {Path(server[0]).name}: {len(payload)} bytes and clean EOF', flush=True)
            return address
        except (RuntimeError, subprocess.TimeoutExpired) as error:
            # The logged address includes the server's pre-shared key.
            diagnostic = '\n'.join(line for line in log.read_text(errors='replace').splitlines()
                                   if not line.startswith('#'))
            raise RuntimeError(f'{error}\n{diagnostic}') from error
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('swift_pipe', type=Path)
    parser.add_argument('go_tailcat', type=Path)
    options = parser.parse_args()
    swift_pipe = str(options.swift_pipe.resolve(strict=True))
    go_tailcat = str(options.go_tailcat.resolve(strict=True))
    with tempfile.TemporaryDirectory(prefix='tailcat-pipe-') as scratch:
        directory = Path(scratch)
        environment = dict(os.environ, HOME=scratch, XDG_CONFIG_HOME=scratch)
        # Go's default mode is the one-shot stdout server when no address is supplied.
        exchange([go_tailcat, '--key=new'], [swift_pipe, 'connect'], None, directory, environment)
        identity = directory / 'server.private.json'
        subprocess.run([go_tailcat, 'genkey', f'--key={identity}', '--fixed-region'],
                       stdout=subprocess.DEVNULL, check=True, timeout=45, env=environment)
        server = [swift_pipe, 'serve', '--key', str(identity)]
        address = exchange(server, [go_tailcat], None, directory, environment)
        exchange(server, [go_tailcat], address, directory, environment)


if __name__ == '__main__':
    main()
