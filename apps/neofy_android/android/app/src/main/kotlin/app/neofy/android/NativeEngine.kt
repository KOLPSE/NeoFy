package app.neofy.android

/** Puente JNI hacia libneofy_engine.so (Rust + librespot). Solo control y PCM. */
object NativeEngine {
    init { System.loadLibrary("neofy_engine") }

    external fun nativeStart(): Boolean
    external fun nativeRead(buf: ShortArray, len: Int): Int
    external fun nativeStop()
    external fun nativeRelease(): Boolean
    external fun nativeVersion(): String
}
