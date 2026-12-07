package studio.luma.breath.audio

/** Shared signal contract for platform-specific capture backends. PCM never leaves the backend. */
data class AudioFeatures(
    val levels: FloatArray = FloatArray(4), // overall, low, mid, high; normalized 0..1
    val beat: Float = 0f,
    val spectrum: FloatArray = FloatArray(32),
    val rmsDB: Float = -120f,
    /** Monotonic seconds, matching the shared Apple contract; zero means no sample yet. */
    val timestamp: Double = 0.0,
    /** Compressed, gated FFT levels before temporal smoothing, matching Apple. */
    val rawLevels: FloatArray = FloatArray(4),
    /** Instant fine center spectrum, independent from the panel's 32 smoothed bands. */
    val detailedSpectrum: FloatArray = FloatArray(256)
) {
    companion object { val silent = AudioFeatures() }
}

interface AudioSignalSource {
    fun start(onFeatures: (AudioFeatures) -> Unit, onState: (Boolean, String) -> Unit)
    fun stop()
}
