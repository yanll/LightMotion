package studio.luma.breath.rendering

import kotlin.math.exp

/** Match Apple's band balancing: sustained loudness leaves room for musical accents. */
internal class RingLightDynamics {
    private var average = 0f
    private var peak = 0.06f

    fun target(level: Float, sensitivity: Float, delta: Float): Float {
        val input = level.coerceIn(0f, 1f)
        val dt = delta.coerceAtLeast(0f)
        average += (input-average)*(1f-exp(-dt/0.35f))
        val accent = (input-average).coerceAtLeast(0f)
        peak = maxOf(0.06f, accent, peak*exp(-dt/0.8f))
        val contrast = accent/(0.06f+peak)
        return 1.35f*(0.35f*gain(input,sensitivity)+0.65f*gain(contrast,sensitivity))
    }

    companion object {
        fun gain(level: Float, sensitivity: Float): Float {
            val x = level.coerceIn(0f,1f)
            val gain = sensitivity.coerceIn(0.5f,2.5f)
            return x*gain/(1f+(gain-1f)*x)
        }
    }
}
