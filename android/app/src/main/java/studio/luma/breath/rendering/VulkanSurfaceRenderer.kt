package studio.luma.breath.rendering

import android.app.Activity
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.view.Choreographer
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.os.Build
import studio.luma.breath.effects.EffectCatalog
import studio.luma.breath.audio.AudioFeatures
import kotlin.math.exp
import java.util.concurrent.CountDownLatch

/** UI state and frame scheduling live on main; Vulkan objects live on one render thread. */
class VulkanSurfaceRenderer(
    private val activity: Activity,
    private val view: SurfaceView,
    private val onError: (String) -> Unit
) : SurfaceHolder.Callback, Choreographer.FrameCallback {
    private val thread = HandlerThread("Luma-Vulkan").apply { start() }
    private val handler = Handler(thread.looper)
    private var handle = 0L
    private var ready = false
    private var active = false
    private var failed = false
    private var pending = false
    private var redrawRequested = false
    private var closed = false
    private var surfaceGeneration = 0
    private var elapsed = 0.0
    private var lastFrame = 0L
    private var latestFeatures = AudioFeatures.silent
    private val audioLevels = FloatArray(4)
    private val audioReleaseSpeed = FloatArray(4) { 3f }
    private var ringDynamics = Array(4) { RingLightDynamics() }
    private var audioBeat = 0f
    private var audioDrive = 0f
    private val spectrum = FloatArray(288)
    var audioSensitivity = 1.5f
        private set
    var backgroundEnabled = true
        private set
    var audioEnabled = false
        private set
    var intensity = 1f
        private set
    var effectIndex = 0
        private set

    fun restore(state: Bundle?) {
        audioSensitivity = state?.getFloat("sensitivity",1.5f) ?: 1.5f
        backgroundEnabled = state?.getBoolean("background", true) ?: true
        intensity = state?.getFloat("intensity") ?: 1f
        elapsed = state?.getDouble("elapsed") ?: 0.0
        effectIndex = (state?.getInt("effect") ?: 0).coerceIn(EffectCatalog.all.indices)
    }
    fun save(state: Bundle) {
        state.putFloat("sensitivity", audioSensitivity)
        state.putBoolean("background", backgroundEnabled)
        state.putFloat("intensity", intensity)
        state.putDouble("elapsed", elapsed); state.putInt("effect", effectIndex)
    }
    fun selectEffect(index: Int) {
        require(index in EffectCatalog.all.indices)
        if (index == effectIndex) return
        val previousEffect = EffectCatalog.all[effectIndex].id
        effectIndex = index; elapsed = 0.0; lastFrame = 0
        val effect = EffectCatalog.all[index].id
        if (effect == "aurora") backgroundEnabled = false
        else if (previousEffect == "aurora" || effect == "cyber") backgroundEnabled = true
        audioReleaseSpeed.fill(3f)
        ringDynamics = Array(4) { RingLightDynamics() }
        redraw()
    }
    fun setBackgroundEnabled(value: Boolean) { backgroundEnabled = value; redraw() }
    fun updateSensitivity(value: Float) { audioSensitivity = value.coerceIn(0.5f,2.5f) }
    fun updateIntensity(value: Float) { intensity = value.coerceIn(0.3f, 1.8f); redraw() }
    fun setAudioEnabled(value: Boolean) {
        audioEnabled = value
        if (!value) clearAudio()
        redraw()
    }
    fun submitAudio(features: AudioFeatures) { latestFeatures = features }
    fun clearAudio() { latestFeatures = AudioFeatures.silent; spectrum.fill(0f); audioLevels.fill(0f); audioReleaseSpeed.fill(3f); ringDynamics = Array(4) { RingLightDynamics() }; audioBeat = 0f; audioDrive = 0f; redraw() }
    fun setActive(value: Boolean) { active = value; lastFrame = 0; schedule() }
    fun close() {
        if (closed) return
        closed = true; active = false; ready = false; surfaceGeneration++
        schedule()
        view.holder.removeCallback(this)
        // Release GPU/native-window references before stopping their owning thread.
        destroyNativeSurface()
        thread.quitSafely()
    }

    private fun schedule() {
        Choreographer.getInstance().removeFrameCallback(this)
        if (!closed && active && ready && !failed) Choreographer.getInstance().postFrameCallback(this)
    }
    private fun redraw() {
        if (closed || !ready || failed) return
        if (pending) { redrawRequested = true; return }
        pending = true
        val time = elapsed.toFloat(); val light = intensity; val selected = effectIndex
        val currentSpectrum = spectrum.copyOf()
        val showBackground = backgroundEnabled
        val audio = audioLevels.copyOf()
        val motion = floatArrayOf(audioBeat, audioDrive, if (audioEnabled) 1f else 0f, 0f)
        handler.post {
            try {
                if (handle != 0L && !VulkanBridge.nativeDraw(handle, time, light, selected, audio, motion, showBackground, currentSpectrum)) reportError("Vulkan 渲染中断")
            } catch (error: Exception) { reportError(error.message ?: "Vulkan 渲染失败") }
            finally {
                activity.runOnUiThread {
                    pending = false
                    if (redrawRequested) { redrawRequested = false; redraw() }
                }
            }
        }
    }
    override fun doFrame(frameTimeNanos: Long) {
        val delta = if (lastFrame != 0L) minOf((frameTimeNanos-lastFrame)/1e9,0.1).toFloat() else 1f/60f
        if (lastFrame != 0L) elapsed += delta.toDouble()
        updateAudio(delta, frameTimeNanos)
        lastFrame = frameTimeNanos; redraw(); schedule()
    }
    private fun updateAudio(delta: Float, now: Long) {
        if (!audioEnabled) { spectrum.fill(0f); audioLevels.fill(0f); audioReleaseSpeed.fill(3f); audioBeat = 0f; audioDrive = 0f; return }
        val nowSeconds = now / 1e9
        val stale = latestFeatures.timestamp == 0.0 || nowSeconds-latestFeatures.timestamp > 0.25
        val isRing = EffectCatalog.all[effectIndex].ringAudio
        val source = if (isRing) latestFeatures.rawLevels else latestFeatures.levels
        for (i in 0..3) {
            val target = if (isRing) ringDynamics[i].target(if (stale) 0f else source[i],audioSensitivity,delta)
                         else if (stale) 0f else (source[i]*audioSensitivity).coerceAtMost(1.35f)
            if (isRing) {
                if (target >= audioLevels[i]) {
                    audioReleaseSpeed[i] = 3f
                    val strength = (target/1.35f).coerceIn(0f,1f)
                    val attack = 0.016f-0.008f*strength
                    audioLevels[i] += (target-audioLevels[i])*(1f-exp(-delta/attack))
                } else {
                    // Match Apple: release speed grows linearly, with an exact constant-acceleration step.
                    val step = audioReleaseSpeed[i]*delta+0.5f*45f*delta*delta
                    audioReleaseSpeed[i] += 45f*delta
                    audioLevels[i] = maxOf(target,audioLevels[i]-step)
                }
            } else {
                audioReleaseSpeed[i] = 3f
                audioLevels[i] += (target-audioLevels[i])*(1f-exp(-delta/0.028f))
            }
        }
        for (i in 0 until 32) spectrum[i] = if (stale) 0f else latestFeatures.spectrum[i]
        for (i in 0 until 256) {
            val target = if (stale) 0f else RingLightDynamics.gain(latestFeatures.detailedSpectrum[i],audioSensitivity)
            val index = 32+i
            val tau = if (target > spectrum[index]) 0.008f else 0.045f
            spectrum[index] += (target-spectrum[index])*(1f-exp(-delta/tau))
        }
        val targetBeat = if (isRing) RingLightDynamics.gain(latestFeatures.beat,audioSensitivity)
                         else (latestFeatures.beat*audioSensitivity).coerceAtMost(1f)
        audioBeat = if (stale) audioBeat*exp(-delta/0.13f) else targetBeat
        audioDrive += delta*(audioLevels[0]*1.5f+audioLevels[1]*2f+audioBeat*1.4f)
    }
    override fun surfaceCreated(holder: SurfaceHolder) {
        if (closed) return
        val generation = ++surfaceGeneration
        if (Build.VERSION.SDK_INT >= 30) {
            @Suppress("DEPRECATION")
            val display = view.display ?: activity.windowManager.defaultDisplay
            holder.surface.setFrameRate(display.refreshRate, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT)
        }
        handler.post {
            try {
                handle = VulkanBridge.nativeCreate(holder.surface, activity.assets)
                activity.runOnUiThread {
                    if (!closed && generation == surfaceGeneration) { ready = true; redraw(); schedule() }
                }
            } catch (error: Exception) { reportError(error.message ?: "设备不支持 Vulkan") }
        }
    }
    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        if (closed) return
        handler.post {
            if (handle != 0L) {
                try { VulkanBridge.nativeResize(handle, width, height) }
                catch (error: Exception) { reportError(error.message ?: "调整尺寸失败") }
            }
        }
        redraw()
    }
    override fun surfaceDestroyed(holder: SurfaceHolder) {
        if (closed) return
        surfaceGeneration++
        ready = false; schedule()
        destroyNativeSurface()
    }
    private fun destroyNativeSurface() {
        val done = CountDownLatch(1)
        val accepted = handler.post {
            try { if (handle != 0L) VulkanBridge.nativeDestroy(handle); handle = 0 }
            finally { done.countDown() }
        }
        if (accepted) done.await()
    }
    private fun reportError(message: String) {
        activity.runOnUiThread { if (!closed && !failed) { failed = true; schedule(); onError(message) } }
    }
}
