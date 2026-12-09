package studio.luma.breath.audio

import android.annotation.TargetApi
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.projection.MediaProjection
import android.os.Handler
import android.os.Looper
import android.media.MediaRecorder
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/** Android implementation of AudioSignalSource using system playback capture and FFT. */
@TargetApi(29)
internal class AndroidPlaybackAudioCapture(
    private val projection: MediaProjection
) : AudioSignalSource {
    private val main = Handler(Looper.getMainLooper())
    private val latest = AtomicReference<AudioFeatures?>(null)
    private val dispatchPending = AtomicBoolean(false)
    @Volatile private var running = false
    @Volatile private var recorder: AudioRecord? = null
    @Volatile private var worker: Thread? = null
    @Volatile private var projectionCallback: MediaProjection.Callback? = null
    private var featureCallback: ((AudioFeatures) -> Unit)? = null
    private var stateCallback: ((Boolean, String) -> Unit)? = null

    override fun start(onFeatures: (AudioFeatures) -> Unit, onState: (Boolean, String) -> Unit) {
        if (running) return
        featureCallback = onFeatures
        stateCallback = onState
        running = true
        val callback = object : MediaProjection.Callback() {
            override fun onStop() { fail("屏幕共享权限已结束") }
        }
        projectionCallback = callback
        try {
            projection.registerCallback(callback, main)
        } catch (_: RuntimeException) {
            running = false
            runCatching { projection.stop() }
            onFeatures(AudioFeatures.silent)
            onState(false, "无法监听屏幕共享状态")
            return
        }
        onState(true, "正在分析系统播放音频")
        worker = Thread({ captureLoop() }, "Luma-Android-Audio").also { it.start() }
    }

    override fun stop() {
        val wasRunning = running
        running = false
        latest.set(null)
        val record = recorder
        recorder = null
        runCatching { if (record?.recordingState == AudioRecord.RECORDSTATE_RECORDING) record.stop() }
        worker?.interrupt()
        worker = null
        projectionCallback?.let { runCatching { projection.unregisterCallback(it) } }
        projectionCallback = null
        runCatching { projection.stop() }
        main.post { featureCallback?.invoke(AudioFeatures.silent); if (wasRunning) stateCallback?.invoke(false, "音频律动已关闭") }
    }

    private fun captureLoop() {
        val size = FFT_SIZE
        val hop = HOP_SIZE
        val minBuffer = AudioRecord.getMinBufferSize(SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        if (minBuffer <= 0) { fail("当前设备不支持系统音频采集"); return }
        val record = try {
            val config = AudioPlaybackCaptureConfiguration.Builder(projection)
                .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                .addMatchingUsage(AudioAttributes.USAGE_GAME)
                .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
                .build()
            AudioRecord.Builder()
                .setAudioFormat(AudioFormat.Builder().setSampleRate(SAMPLE_RATE)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setChannelMask(AudioFormat.CHANNEL_IN_MONO).build())
                .setBufferSizeInBytes(max(minBuffer, size * 4))
                .setAudioPlaybackCaptureConfig(config)
                .build()
        } catch (_: SecurityException) {
            fail("系统播放音频权限不可用"); return
        } catch (_: RuntimeException) {
            fail("当前设备无法创建系统音频采集器"); return
        }
        recorder = record
        val samples = ShortArray(size)
        val input = ShortArray(hop)
        val real = DoubleArray(size)
        val imaginary = DoubleArray(size)
        val bins = FloatArray(size / 2)
        val previousSpectrum = FloatArray(32)
        val smoothSpectrum = FloatArray(32)
        val smoothLevels = FloatArray(4)
        var buffered = 0
        var lastAnalysis = System.nanoTime()
        var fluxAverage = 0.02f
        var bassAverage = 0f
        var previousBass = 0f
        var beat = 0f
        var lastBeat = 0L
        try {
            record.startRecording()
            if (record.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
                fail("无法启动系统播放音频采集"); return
            }
            while (running && !Thread.currentThread().isInterrupted) {
                val count = record.read(input, 0, hop, AudioRecord.READ_BLOCKING)
                if (count < 0) { fail("系统音频采集读取失败（$count）"); break }
                if (count == 0) continue
                System.arraycopy(samples, count, samples, 0, size - count)
                System.arraycopy(input, 0, samples, size - count, count)
                buffered = min(size, buffered + count)
                if (buffered < size) continue

                val now = System.nanoTime()
                val dt = ((now - lastAnalysis) / 1e9).toFloat().coerceIn(0.005f, 0.1f)
                lastAnalysis = now
                var rms = 0.0
                for (i in 0 until size) {
                    val value = samples[i].toDouble() / 32768.0
                    rms += value * value
                    real[i] = value * WINDOW[i]
                    imaginary[i] = 0.0
                }
                rms = sqrt(rms / size)
                val db = (20.0 * log10(max(rms, 1e-6))).toFloat()
                val gate = ((db + 68f) / 12f).coerceIn(0f, 1f)
                fft(real, imaginary)
                for (i in bins.indices) bins[i] = (real[i] * real[i] + imaginary[i] * imaginary[i]).toFloat()
                val rawLevels = floatArrayOf(
                    compress(rms.toFloat(), gate),
                    compress(bandAmplitude(bins, 35.0, 220.0), gate),
                    compress(bandAmplitude(bins, 220.0, 2500.0), gate),
                    compress(bandAmplitude(bins, 2500.0, min(14000.0, SAMPLE_RATE * 0.48)), gate)
                )
                for (i in 0..3) smoothLevels[i] = follow(smoothLevels[i], rawLevels[i], dt, 0.025f, 0.19f)
                var flux = 0f
                for (band in 0 until 32) {
                    val level = compress(bandAmplitude(bins, PANEL_EDGES[band], min(PANEL_EDGES[band + 1], SAMPLE_RATE * 0.48)), gate)
                    flux += max(0f, level - previousSpectrum[band]) * level * level
                    previousSpectrum[band] = level
                    smoothSpectrum[band] = follow(smoothSpectrum[band], level, dt, 0.016f, 0.16f)
                }
                val detailed = FloatArray(256) { index ->
                    compress(bandAmplitude(bins, FINE_EDGES[index], min(FINE_EDGES[index + 1], SAMPLE_RATE * 0.48)), gate)
                }
                flux /= 32f
                // Same onset rule as Apple and Windows: spectral flux, or a clear bass jump.
                val bass = rawLevels[1]
                val onset = db > -58f && now - lastBeat > 190_000_000L &&
                    (flux > max(0.035f, fluxAverage * 1.85f) || (bass > bassAverage + 0.17f && bass > previousBass + 0.055f && bass > 0.32f))
                if (onset) {
                    beat = 1f
                    lastBeat = now
                } else beat *= exp(-dt / 0.17f)
                fluxAverage += (flux - fluxAverage) * (1f - exp(-dt / 0.7f))
                bassAverage += (bass - bassAverage) * (1f - exp(-dt / 0.35f))
                previousBass = bass
                publish(AudioFeatures(smoothLevels.copyOf(), beat, smoothSpectrum.copyOf(), db, now / 1e9, rawLevels.copyOf(), detailed))
            }
        } catch (_: SecurityException) {
            fail("系统播放音频权限已失效")
        } catch (_: IllegalStateException) {
            if (running) fail("系统播放音频采集已停止")
        } finally {
            if (recorder === record) recorder = null
            runCatching { if (record.recordingState == AudioRecord.RECORDSTATE_RECORDING) record.stop() }
            runCatching { record.release() }
            if (worker === Thread.currentThread()) worker = null
        }
    }

    private fun publish(features: AudioFeatures) {
        latest.set(features)
        if (!dispatchPending.compareAndSet(false, true)) return
        main.post {
            dispatchPending.set(false)
            latest.getAndSet(null)?.let { if (running) featureCallback?.invoke(it) }
        }
    }

    private fun fail(message: String) {
        if (!running) return
        running = false
        val record = recorder
        recorder = null
        runCatching { if (record?.recordingState == AudioRecord.RECORDSTATE_RECORDING) record.stop() }
        projectionCallback?.let { runCatching { projection.unregisterCallback(it) } }
        projectionCallback = null
        runCatching { projection.stop() }
        main.post { latest.set(null); featureCallback?.invoke(AudioFeatures.silent); stateCallback?.invoke(false, message) }
    }

    private fun bandAmplitude(power: FloatArray, lowHz: Double, highHz: Double): Float {
        val first = (lowHz * FFT_SIZE / SAMPLE_RATE).toInt().coerceIn(1, power.lastIndex)
        val last = (highHz * FFT_SIZE / SAMPLE_RATE).toInt().coerceIn(first, power.lastIndex)
        var sum = 0.0
        for (i in first..last) sum += power[i]
        return (sqrt(sum) * NORMALIZATION).toFloat()
    }

    private fun compress(amplitude: Float, gate: Float): Float =
        ((20f * log10(max(amplitude, 1e-6f)) + 62f) / 52f).coerceIn(0f, 1f) * gate

    private fun follow(old: Float, value: Float, dt: Float, attack: Float, release: Float): Float {
        val tau = if (value > old) attack else release
        return old + (value - old) * (1f - exp(-dt / tau))
    }

    private fun fft(real: DoubleArray, imaginary: DoubleArray) {
        var j = 0
        for (i in 1 until FFT_SIZE) {
            var bit = FFT_SIZE shr 1
            while (j and bit != 0) { j = j xor bit; bit = bit shr 1 }
            j = j xor bit
            if (i < j) { val r = real[i]; real[i] = real[j]; real[j] = r; val im = imaginary[i]; imaginary[i] = imaginary[j]; imaginary[j] = im }
        }
        var length = 2
        while (length <= FFT_SIZE) {
            val angle = -2.0 * PI / length
            val stepReal = cos(angle); val stepImaginary = sin(angle)
            for (start in 0 until FFT_SIZE step length) {
                var wr = 1.0; var wi = 0.0
                for (offset in 0 until length / 2) {
                    val even = start + offset; val odd = even + length / 2
                    val tr = real[odd] * wr - imaginary[odd] * wi
                    val ti = real[odd] * wi + imaginary[odd] * wr
                    real[odd] = real[even] - tr; imaginary[odd] = imaginary[even] - ti
                    real[even] += tr; imaginary[even] += ti
                    val nextWr = wr * stepReal - wi * stepImaginary
                    wi = wr * stepImaginary + wi * stepReal; wr = nextWr
                }
            }
            length *= 2
        }
    }

    private companion object {
        const val SAMPLE_RATE = 48_000
        const val FFT_SIZE = 2048
        const val HOP_SIZE = 512
        val WINDOW = DoubleArray(FFT_SIZE) { 0.5 - 0.5 * cos(2.0 * PI * it / (FFT_SIZE - 1)) }
        // Hann amplitude normalization 2/Σw, identical to Apple and Windows.
        val NORMALIZATION = 2.0 / WINDOW.sum()
        val PANEL_EDGES = DoubleArray(33) { 35.0 * Math.pow(400.0, it / 32.0) }
        val FINE_EDGES = DoubleArray(257) { 35.0 * Math.pow(400.0, it / 256.0) }
    }
}
