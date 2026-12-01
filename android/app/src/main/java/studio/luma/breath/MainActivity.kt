package studio.luma.breath

import android.app.Activity
import android.app.AlertDialog
import android.os.*
import android.graphics.Color
import android.graphics.Typeface
import android.view.*
import android.widget.*
import studio.luma.breath.effects.EffectCatalog
import studio.luma.breath.rendering.VulkanSurfaceRenderer

/** Native controls only. Frame scheduling and GPU ownership are in rendering/. */
class MainActivity : Activity() {
    private lateinit var renderer: VulkanSurfaceRenderer
    private lateinit var pauseButton: Button
    private lateinit var status: TextView
    private lateinit var subtitle: TextView
    private lateinit var surfaceView: SurfaceView
    private val cyan=Color.rgb(153,237,240)
    private fun dp(n:Int)=(n*resources.displayMetrics.density).toInt()
    override fun onCreate(savedInstanceState:Bundle?) {
        super.onCreate(savedInstanceState)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.rgb(5,8,15)
        window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_LAYOUT_STABLE or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
        val root = FrameLayout(this); root.setBackgroundColor(Color.rgb(5,8,15)); setContentView(root)
        surfaceView = SurfaceView(this)
        renderer=VulkanSurfaceRenderer(this,surfaceView) { message ->
            AlertDialog.Builder(this).setTitle("无法启动实时光影").setMessage(message).setPositiveButton("关闭") { _,_->finish() }.show()
        }
        renderer.restore(savedInstanceState)
        root.addView(surfaceView, FrameLayout.LayoutParams(-1,-1)); surfaceView.holder.addCallback(renderer)
        fun label(text: String, size: Float, color: Int): TextView = TextView(this).apply {
            this.text=text; textSize=size; setTextColor(color); gravity=Gravity.CENTER
            typeface=Typeface.create("sans-serif",Typeface.NORMAL)
        }
        val header = LinearLayout(this).apply { orientation=LinearLayout.VERTICAL; gravity=Gravity.CENTER }
        root.addView(header,FrameLayout.LayoutParams(-1,-2,Gravity.TOP).apply { topMargin=dp(44) })
        val picker=Spinner(this).apply {
            contentDescription="光影特效"
            adapter=ArrayAdapter(this@MainActivity,android.R.layout.simple_spinner_dropdown_item,EffectCatalog.all.map { it.name })
            setSelection(renderer.effectIndex)
            onItemSelectedListener=object:AdapterView.OnItemSelectedListener {
                override fun onItemSelected(parent:AdapterView<*>?,view:View?,position:Int,id:Long) { renderer.selectEffect(position); updateLabels() }
                override fun onNothingSelected(parent:AdapterView<*>?) {}
            }
        }
        header.addView(picker,LinearLayout.LayoutParams(dp(200),dp(40)))
        header.addView(label("L U M A   /   光 影 动 效",10f,Color.rgb(154,158,168)))
        header.addView(label("让光，慢下来。",34f,Color.rgb(242,243,248)).apply { typeface=Typeface.create("sans-serif-light",0) },LinearLayout.LayoutParams(-1,-2).apply { topMargin=dp(20) })
        subtitle=label("",12f,Color.rgb(174,180,195))
        header.addView(subtitle,LinearLayout.LayoutParams(-1,-2).apply { topMargin=dp(11) })
        val footer = LinearLayout(this).apply { orientation=LinearLayout.VERTICAL; gravity=Gravity.CENTER }
        root.addView(footer,FrameLayout.LayoutParams(-1,-2,Gravity.BOTTOM).apply { bottomMargin=dp(42) })
        status = label("●  呼吸进行中",12f,cyan); footer.addView(status)
        footer.addView(label("轻触画面，暂停这一刻",11f,Color.rgb(109,115,131)),LinearLayout.LayoutParams(-1,-2).apply { topMargin=dp(10) })
        val controls = LinearLayout(this).apply { gravity=Gravity.CENTER_VERTICAL }
        footer.addView(controls,LinearLayout.LayoutParams(-2,dp(48)).apply { topMargin=dp(31) })
        pauseButton=Button(this).apply { text="暂停呼吸"; isAllCaps=false; textSize=13f; setTextColor(Color.rgb(224,231,245)); backgroundTintList=android.content.res.ColorStateList.valueOf(Color.rgb(35,43,60)); setOnClickListener { toggle() } }
        controls.addView(pauseButton,LinearLayout.LayoutParams(dp(125),dp(48)))
        controls.addView(label("光强",11f,Color.rgb(140,146,160)),LinearLayout.LayoutParams(dp(49),-2))
        controls.addView(SeekBar(this).apply { max=150; progress=((renderer.intensity-0.3f)*100).toInt(); contentDescription="光强"; progressTintList=android.content.res.ColorStateList.valueOf(cyan); thumbTintList=android.content.res.ColorStateList.valueOf(cyan); setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(s:SeekBar?,p:Int,user:Boolean) { renderer.updateIntensity(0.3f+p/100f) }
            override fun onStartTrackingTouch(s:SeekBar?) {} override fun onStopTrackingTouch(s:SeekBar?) {}
        }) },LinearLayout.LayoutParams(dp(114),-2))
        footer.addView(label("V U L K A N   ·   R E A L T I M E   L I G H T",8f,Color.rgb(89,97,113)),LinearLayout.LayoutParams(-1,-2).apply { topMargin=dp(29) })
        // The hit region follows the rendered orb, independent of device aspect ratio.
        surfaceView.setOnTouchListener { _, event ->
            if (event.action == android.view.MotionEvent.ACTION_UP) {
                val dx=event.x-surfaceView.width/2f; val dy=event.y-surfaceView.height/2f
                val radius=minOf(surfaceView.width,surfaceView.height)*0.31f
                if(dx*dx+dy*dy<radius*radius) toggle()
            }; true
        }
        surfaceView.contentDescription="光影画面，点按暂停或继续"
        surfaceView.setOnClickListener { toggle() }
        if (Build.VERSION.SDK_INT >= 23) {
            val current=surfaceView.display ?: windowManager.defaultDisplay
            val mode=current.supportedModes.filter { it.physicalWidth==current.mode.physicalWidth && it.physicalHeight==current.mode.physicalHeight }.maxByOrNull { it.refreshRate }
            if (mode!=null) window.attributes=window.attributes.apply { preferredDisplayModeId=mode.modeId }
        }
        updateLabels()
    }
    private fun toggle() { renderer.toggle(); updateLabels() }
    private fun updateLabels() {
        if(!::status.isInitialized || !::pauseButton.isInitialized) return
        val effect=EffectCatalog.all[renderer.effectIndex]
        pauseButton.text=if(renderer.paused) "继续播放" else "暂停播放"
        status.text=if(renderer.paused) "○  光停在这一刻" else "●  ${effect.name} · 播放中"
        subtitle.text=effect.description
    }
    override fun onResume() { super.onResume(); renderer.setActive(true) }
    override fun onPause() { renderer.setActive(false); super.onPause() }
    override fun onSaveInstanceState(out:Bundle) { renderer.save(out); super.onSaveInstanceState(out) }
    override fun onDestroy() { renderer.close(); super.onDestroy() }
}
