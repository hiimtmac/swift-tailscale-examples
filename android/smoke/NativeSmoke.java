import com.example.tailnet.swift.TailnetDemoJNI;
import java.nio.file.Files;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;

/** Exercises generated JNI, Swift async completion and exception propagation without credentials. */
public final class NativeSmoke {
    public static void main(String[] args) throws Exception {
        if (!TailnetDemoJNI.nativeVersion().equals("TailnetDemoCore / swift-java 0.7.0 JNI")) {
            throw new AssertionError("Wrong native bridge version");
        }
        var directory = Files.createTempDirectory("tailnet-jni-smoke-");
        try {
            TailnetDemoJNI.beginNode(directory.toString(), "");
            try {
                TailnetDemoJNI.proxyInfo().get(10, TimeUnit.SECONDS);
                throw new AssertionError("Enrollment without an auth key unexpectedly succeeded");
            } catch (ExecutionException expected) {
                if (expected.getCause() == null || !expected.getCause().getMessage().contains("auth key")) {
                    throw new AssertionError("Expected the Swift enrollment-key error", expected);
                }
            } finally {
                TailnetDemoJNI.disconnectNode().get(10, TimeUnit.SECONDS);
            }
            // Exercise synchronous startup reservation and immediate cancellation repeatedly.
            for (int attempt = 0; attempt < 25; attempt++) {
                TailnetDemoJNI.beginNode(directory.toString(), "");
                TailnetDemoJNI.disconnectNode().get(10, TimeUnit.SECONDS);
            }
            System.out.println("PASS: generated JNI, async error completion, 25 immediate start/stop cycles");
        } finally {
            Files.delete(directory);
        }
    }
}
