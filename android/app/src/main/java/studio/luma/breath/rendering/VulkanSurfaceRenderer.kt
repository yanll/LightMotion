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
    var paused = false
        private set
    var intensity = 1f
        private set
    var effectIndex = 0
        private set

    fun restore(state: Bundle?) {
        paused = state?.getBoolean("paused") ?: false
        intensity = state?.getFloat("intensity") ?: 1f
        elapsed = state?.getDouble("elapsed") ?: 0.0
        effectIndex = (state?.getInt("effect") ?: 0).coerceIn(EffectCatalog.all.indices)
    }
    fun save(state: Bundle) {
        state.putBoolean("paused", paused); state.putFloat("intensity", intensity)
        state.putDouble("elapsed", elapsed); state.putInt("effect", effectIndex)
    }
    fun selectEffect(index: Int) {
        require(index in EffectCatalog.all.indices)
        if (index == effectIndex) return
        effectIndex = index; elapsed = 0.0; lastFrame = 0
        redraw()
    }
    fun updateIntensity(value: Float) { intensity = value.coerceIn(0.3f, 1.8f); redraw() }
    fun toggle() { paused = !paused; lastFrame = 0; redraw(); schedule() }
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
        if (!closed && active && ready && !paused && !failed) Choreographer.getInstance().postFrameCallback(this)
    }
    private fun redraw() {
        if (closed || !ready || failed) return
        if (pending) { redrawRequested = true; return }
        pending = true
        val time = elapsed.toFloat(); val light = intensity; val selected = effectIndex
        handler.post {
            try {
                if (handle != 0L && !VulkanBridge.nativeDraw(handle, time, light, selected)) reportError("Vulkan 渲染中断")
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
        if (lastFrame != 0L && !paused) elapsed += minOf((frameTimeNanos - lastFrame) / 1e9, 0.1)
        lastFrame = frameTimeNanos; redraw(); schedule()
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
                try { VulkanBridge.nativeResize(handle) }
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
