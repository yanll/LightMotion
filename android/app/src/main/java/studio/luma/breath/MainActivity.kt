package studio.luma.breath

import android.app.Activity
import android.app.AlertDialog
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.os.*
import android.view.*
import android.widget.*
import studio.luma.breath.effects.EffectCatalog
import studio.luma.breath.rendering.VulkanSurfaceRenderer

/** Keep the effect canvas clear; controls live in the settings popup. */
class MainActivity : Activity() {
    private lateinit var renderer: VulkanSurfaceRenderer
    private lateinit var root: FrameLayout
    private lateinit var surfaceView: SurfaceView
    private lateinit var settingsButton: ImageButton
    private var settingsPopup: PopupWindow? = null
    private val cyan = Color.rgb(153,237,240)
    private fun dp(n:Int) = (n*resources.displayMetrics.density).toInt()

    override fun onCreate(savedInstanceState:Bundle?) {
        super.onCreate(savedInstanceState)
        window.setFlags(android.view.WindowManager.LayoutParams.FLAG_FULLSCREEN, android.view.WindowManager.LayoutParams.FLAG_FULLSCREEN)
        window.statusBarColor = Color.BLACK
        window.navigationBarColor = Color.BLACK
        window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_LAYOUT_STABLE or
            View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or
            View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
        root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }
        setContentView(root)
        surfaceView = SurfaceView(this)
        renderer = VulkanSurfaceRenderer(this,surfaceView) { message ->
            AlertDialog.Builder(this).setTitle("无法启动实时光影").setMessage(message).setPositiveButton("关闭") { _,_->finish() }.show()
        }
        renderer.restore(savedInstanceState)
        root.addView(surfaceView, FrameLayout.LayoutParams(-1,-1))
        surfaceView.holder.addCallback(renderer)

        settingsButton = ImageButton(this).apply {
            setImageResource(android.R.drawable.ic_menu_preferences)
            imageTintList = android.content.res.ColorStateList.valueOf(Color.WHITE)
            background = ColorDrawable(Color.TRANSPARENT)
            contentDescription = "设置"
            setOnClickListener { toggleSettings() }
        }
        root.addView(settingsButton, FrameLayout.LayoutParams(dp(48),dp(48),Gravity.BOTTOM or Gravity.START).apply {
            leftMargin = dp(16); bottomMargin = dp(16)
        })

        if (Build.VERSION.SDK_INT >= 23) {
            val current = surfaceView.display ?: windowManager.defaultDisplay
            val mode = current.supportedModes.filter { it.physicalWidth==current.mode.physicalWidth && it.physicalHeight==current.mode.physicalHeight }.maxByOrNull { it.refreshRate }
            if (mode != null) window.attributes = window.attributes.apply { preferredDisplayModeId = mode.modeId }
        }
    }

    private fun toggleSettings() {
        settingsPopup?.let { if (it.isShowing) { it.dismiss(); return } }
        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16),dp(14),dp(16),dp(14))
            background = ColorDrawable(Color.argb(128,12,15,22))
        }
        panel.addView(TextView(this).apply {
            text = "设置"; textSize = 15f; setTextColor(Color.WHITE)
            typeface = Typeface.create("sans-serif-medium",Typeface.NORMAL)
        }, LinearLayout.LayoutParams(-1,-2).apply { bottomMargin = dp(10) })
        val picker = Spinner(this).apply {
            contentDescription = "光影特效"
            adapter = ArrayAdapter(this@MainActivity,android.R.layout.simple_spinner_dropdown_item,EffectCatalog.all.map { it.name })
            setSelection(renderer.effectIndex)
            onItemSelectedListener = object:AdapterView.OnItemSelectedListener {
                override fun onItemSelected(parent:AdapterView<*>?,view:View?,position:Int,id:Long) {
                    if (position != renderer.effectIndex) renderer.selectEffect(position)
                }
                override fun onNothingSelected(parent:AdapterView<*>?) {}
            }
        }
        panel.addView(picker,LinearLayout.LayoutParams(-1,dp(44)).apply { bottomMargin=dp(8) })
        val pause = Button(this).apply {
            isAllCaps = false; text = if(renderer.paused) "继续播放" else "暂停播放"
            setTextColor(Color.WHITE); backgroundTintList = android.content.res.ColorStateList.valueOf(Color.argb(180,55,65,82))
            setOnClickListener { renderer.toggle(); text = if(renderer.paused) "继续播放" else "暂停播放" }
        }
        panel.addView(pause,LinearLayout.LayoutParams(-1,dp(44)).apply { bottomMargin=dp(8) })
        panel.addView(TextView(this).apply { text="光强"; textSize=12f; setTextColor(Color.WHITE) })
        panel.addView(SeekBar(this).apply {
            max = 150; progress = ((renderer.intensity-0.3f)*100).toInt()
            contentDescription = "光强"
            progressTintList = android.content.res.ColorStateList.valueOf(cyan)
            thumbTintList = android.content.res.ColorStateList.valueOf(cyan)
            setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(s:SeekBar?,p:Int,user:Boolean) { renderer.updateIntensity(0.3f+p/100f) }
                override fun onStartTrackingTouch(s:SeekBar?) {}
                override fun onStopTrackingTouch(s:SeekBar?) {}
            })
        },LinearLayout.LayoutParams(-1,dp(40)))
        settingsPopup = PopupWindow(panel,dp(300),WindowManager.LayoutParams.WRAP_CONTENT,true).apply {
            setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
            isOutsideTouchable = true
            elevation = dp(8).toFloat()
            setOnDismissListener { settingsPopup = null }
            showAtLocation(root,Gravity.BOTTOM or Gravity.START,dp(16),dp(72))
        }
    }

    override fun onResume() { super.onResume(); if (::renderer.isInitialized) renderer.setActive(true) }
    override fun onPause() { if (::renderer.isInitialized) renderer.setActive(false); super.onPause() }
    override fun onSaveInstanceState(out:Bundle) { renderer.save(out); super.onSaveInstanceState(out) }
    override fun onDestroy() { settingsPopup?.dismiss(); if (::renderer.isInitialized) renderer.close(); super.onDestroy() }
}
