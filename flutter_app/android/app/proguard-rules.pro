# MediaPipe protobuf-lite messages look up instance fields by their original
# names at runtime. R8 otherwise removes fields such as platform_ that are not
# referenced directly by Java/Kotlin, breaking HandLandmarker initialization.
# Retain message fields while continuing to optimize the rest of the app.
-keepclassmembers class * extends com.google.protobuf.GeneratedMessageLite {
    <fields>;
}

# Flogger inspects its caller's stack during Graph initialization; optimizing
# its helpers breaks caller detection ("no caller found on the stack").
# MediaPipe's documented release-build workaround:
# https://github.com/google-ai-edge/mediapipe/issues/5514
-keep class com.google.common.flogger.** { *; }

# Preserve the Java entry points/fields accessed by MediaPipe's native library.
# In particular SerializedMessage.typeName/data are read through JNI rather
# than Java references and must not be renamed or removed.
# https://github.com/google-ai-edge/mediapipe/blob/master/mediapipe/java/com/google/mediapipe/framework/proguard.pgcfg
-keep public interface com.google.mediapipe.framework.* {
    public *;
}
-keep public class com.google.mediapipe.framework.Packet {
    public static *** create(***);
    public long getNativeHandle();
    public void release();
}
-keep public class com.google.mediapipe.framework.PacketCreator {
    *** releaseWithSyncToken(...);
}
-keep public class com.google.mediapipe.framework.MediaPipeException {
    <init>(int, byte[]);
}
-keep class com.google.mediapipe.framework.ProtoUtil$SerializedMessage { *; }
