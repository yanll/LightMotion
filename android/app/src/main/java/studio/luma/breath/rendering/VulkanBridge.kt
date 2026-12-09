package studio.luma.breath.rendering

import android.content.res.AssetManager
import android.view.Surface

internal object VulkanBridge {
    init { System.loadLibrary("luma") }
    external fun nativeCreate(surface: Surface, assets: AssetManager): Long
    external fun nativeDraw(handle: Long, time: Float, intensity: Float, effectIndex: Int, audio: FloatArray, motion: FloatArray, backgroundEnabled: Boolean, spectrum: FloatArray): Boolean
    external fun nativeResize(handle: Long, width: Int, height: Int)
    external fun nativeDestroy(handle: Long)
}
