package studio.luma.breath

import android.app.Activity
import android.app.AlertDialog
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.os.*
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.view.*
import android.widget.*
import studio.luma.breath.audio.AudioProjectionService
import studio.luma.breath.audio.AudioSignalSource
import studio.luma.breath.audio.AndroidPlaybackAudioCapture
import studio.luma.breath.effects.EffectCatalog
import studio.luma.breath.rendering.VulkanSurfaceRenderer

/** Auto-playing canvas; background and music controls live in the settings popup. */
class MainActivity : Activity() {
    private lateinit var renderer: VulkanSurfaceRenderer
    private lateinit var root: FrameLayout
    private lateinit var surfaceView: SurfaceView
    private lateinit var settingsButton: ImageButton
    private var settingsPopup: PopupWindow? = null
    private lateinit var audioButton: ImageButton
    private var audioMessage = "点击音乐律动图标启用系统音频"
    private var sensitivityControl: SeekBar? = null
    private var audioSource: AudioSignalSource? = null
    private var projection: MediaProjection? = null
    private var permissionFlowPending = false
    private val settingsHandler = Handler(Looper.getMainLooper())
    private var settingsPanel: View? = null
    private var pointerInSettings = false
    private var mouseUsedForSettings = false
    private var adjustingSlider = false
    private val hideSettings = object : Runnable {
        override fun run() {
            if (pointerInSettings || settingsPopup?.isShowing != true) return
            if (adjustingSlider || permissionFlowPending || settingsPanel?.hasWindowFocus() == false) {
                settingsHandler.postDelayed(this,2000)
            } else settingsPopup?.dismiss()
        }
    }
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
            setImageResource(R.drawable.ic_more)
            imageTintList = android.content.res.ColorStateList.valueOf(Color.WHITE)
            background = ColorDrawable(Color.TRANSPARENT)
            contentDescription = "设置"
            setOnClickListener { toggleSettings() }
            setOnHoverListener { _, event ->
                mouseUsedForSettings = true
                if (event.actionMasked == MotionEvent.ACTION_HOVER_ENTER) settingsHandler.removeCallbacks(hideSettings)
                if (event.actionMasked == MotionEvent.ACTION_HOVER_EXIT) scheduleSettingsHide()
                false
            }
        }
        root.addView(settingsButton, FrameLayout.LayoutParams(dp(48),dp(48),Gravity.BOTTOM or Gravity.START).apply {
            leftMargin = dp(16); bottomMargin = dp(16)
        })

        audioButton = ImageButton(this).apply {
            setImageResource(R.drawable.ic_play)
            background = android.graphics.drawable.GradientDrawable().apply {
                shape = android.graphics.drawable.GradientDrawable.OVAL
                setColor(Color.TRANSPARENT)
            }
            setPadding(dp(12), dp(12), dp(12), dp(12))
            setOnClickListener {
                if (renderer.audioEnabled) stopAudioCapture("音频律动已关闭") else requestAudioCapture()
            }
        }
        updateAudioUi(false, audioMessage)

        if (Build.VERSION.SDK_INT >= 23) {
            val current = surfaceView.display ?: windowManager.defaultDisplay
            val mode = current.supportedModes.filter { it.physicalWidth==current.mode.physicalWidth && it.physicalHeight==current.mode.physicalHeight }.maxByOrNull { it.refreshRate }
            if (mode != null) window.attributes = window.attributes.apply { preferredDisplayModeId = mode.modeId }
        }
    }

    private fun toggleSettings() {
        settingsPopup?.let { if (it.isShowing) { it.dismiss(); return } }
        val panel = HoverSettingsLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16),dp(14),dp(16),dp(14))
            background = ColorDrawable(Color.argb(128,12,15,22))
            onHoverChanged = { inside ->
                mouseUsedForSettings = true
                pointerInSettings = inside
                settingsHandler.removeCallbacks(hideSettings)
                if (!inside) scheduleSettingsHide()
            }
            onTouchStarted = { fromMouse ->
                if (!fromMouse) { mouseUsedForSettings = false;pointerInSettings = false }
                settingsHandler.removeCallbacks(hideSettings)
            }
        }
        settingsPanel = panel
        val backgroundControl = CheckBox(this).apply {
            text = "显示背景"; setTextColor(Color.WHITE)
            isChecked = renderer.backgroundEnabled
            setOnCheckedChangeListener { _, checked -> renderer.setBackgroundEnabled(checked) }
        }
        val picker = Spinner(this).apply {
            contentDescription = "光影特效"
            adapter = ArrayAdapter(this@MainActivity,android.R.layout.simple_spinner_dropdown_item,EffectCatalog.all.map { it.name })
            setSelection(renderer.effectIndex)
            onItemSelectedListener = object:AdapterView.OnItemSelectedListener {
                override fun onItemSelected(parent:AdapterView<*>?,view:View?,position:Int,id:Long) {
                    if (position != renderer.effectIndex) {
                        renderer.selectEffect(position)
                        backgroundControl.isChecked = renderer.backgroundEnabled
                    }
                }
                override fun onNothingSelected(parent:AdapterView<*>?) {}
            }
        }
        panel.addView(picker,LinearLayout.LayoutParams(-1,dp(44)).apply { bottomMargin=dp(8) })
        (audioButton.parent as? ViewGroup)?.removeView(audioButton)
        val audioControl = LinearLayout(this).apply {
            gravity = Gravity.CENTER
            addView(audioButton, LinearLayout.LayoutParams(dp(64),dp(64)))
        }
        val intensityValue = valueHeading(panel,"光强",renderer.intensity)
        panel.addView(SeekBar(this).apply {
            max = 150; progress = ((renderer.intensity-0.3f)*100).toInt()
            contentDescription = "光强"
            progressTintList = android.content.res.ColorStateList.valueOf(cyan)
            thumbTintList = android.content.res.ColorStateList.valueOf(cyan)
            setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(s:SeekBar?,p:Int,user:Boolean) {
                    renderer.updateIntensity(0.3f+p/100f)
                    intensityValue.text = formatValue(renderer.intensity)
                }
                override fun onStartTrackingTouch(s:SeekBar?) { adjustingSlider = true;settingsHandler.removeCallbacks(hideSettings) }
                override fun onStopTrackingTouch(s:SeekBar?) { adjustingSlider = false;if (!pointerInSettings) scheduleSettingsHide() }
            })
        },LinearLayout.LayoutParams(-1,dp(40)))
        val sensitivityValue = valueHeading(panel,"灵敏度",renderer.audioSensitivity)
        panel.addView(SeekBar(this).apply {
            max = 200; progress = ((renderer.audioSensitivity-0.5f)*100).toInt()
            contentDescription = "灵敏度"
            isEnabled = renderer.audioEnabled
            sensitivityControl = this
            progressTintList = android.content.res.ColorStateList.valueOf(cyan)
            thumbTintList = android.content.res.ColorStateList.valueOf(cyan)
            setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(s:SeekBar?,p:Int,user:Boolean) {
                    renderer.updateSensitivity(0.5f+p/100f)
                    sensitivityValue.text = formatValue(renderer.audioSensitivity)
                }
                override fun onStartTrackingTouch(s:SeekBar?) { adjustingSlider = true;settingsHandler.removeCallbacks(hideSettings) }
                override fun onStopTrackingTouch(s:SeekBar?) { adjustingSlider = false;if (!pointerInSettings) scheduleSettingsHide() }
            })
        },LinearLayout.LayoutParams(-1,dp(40)))
        panel.addView(audioControl,LinearLayout.LayoutParams(-1,dp(64)))
        panel.addView(backgroundControl,LinearLayout.LayoutParams(-1,dp(44)))
        settingsPopup = PopupWindow(panel,dp(300),WindowManager.LayoutParams.WRAP_CONTENT,true).apply {
            setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
            isOutsideTouchable = true
            elevation = dp(8).toFloat()
            setOnDismissListener {
                settingsHandler.removeCallbacks(hideSettings)
                settingsPopup = null;settingsPanel = null;pointerInSettings = false;adjustingSlider = false
                sensitivityControl = null
            }
            showAtLocation(root,Gravity.BOTTOM or Gravity.START,dp(16),dp(72))
        }
    }

    private fun scheduleSettingsHide() {
        settingsHandler.removeCallbacks(hideSettings)
        if (mouseUsedForSettings && settingsPopup?.isShowing == true) settingsHandler.postDelayed(hideSettings,2000)
    }
    private fun formatValue(value:Float) = String.format(java.util.Locale.US,"%.2f",value)
    private fun valueHeading(panel:LinearLayout,title:String,value:Float):TextView {
        val row = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
        row.addView(TextView(this).apply { text=title;textSize=12f;setTextColor(Color.WHITE) },LinearLayout.LayoutParams(0,-2,1f))
        val number = TextView(this).apply {
            text=formatValue(value);textSize=12f;setTextColor(Color.WHITE);typeface=Typeface.MONOSPACE
        }
        row.addView(number)
        panel.addView(row,LinearLayout.LayoutParams(-1,-2))
        return number
    }

    private fun requestAudioCapture() {
        if (permissionFlowPending || renderer.audioEnabled) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            updateAudioUi(false, "系统音频采集需要 Android 10 或更新版本")
            return
        }
        if (checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            updateAudioUi(false, "等待录音权限授权…", pending = true)
            requestPermissions(arrayOf(android.Manifest.permission.RECORD_AUDIO), REQUEST_RECORD_AUDIO)
            return
        }
        launchProjectionConsent()
    }

    private fun launchProjectionConsent() {
        updateAudioUi(false, "等待屏幕共享授权…", pending = true)
        try {
            val manager = getSystemService(MediaProjectionManager::class.java)
            val captureIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                manager.createScreenCaptureIntent(MediaProjectionConfig.createConfigForDefaultDisplay())
            } else manager.createScreenCaptureIntent()
            @Suppress("DEPRECATION") startActivityForResult(captureIntent, REQUEST_PROJECTION)
        } catch (error: RuntimeException) {
            updateAudioUi(false, error.message ?: "无法请求屏幕共享授权")
        }
    }

    @Deprecated("Uses the platform MediaProjection consent activity")
    override fun onActivityResult(requestCode:Int,resultCode:Int,data:Intent?) {
        super.onActivityResult(requestCode,resultCode,data)
        if (requestCode != REQUEST_PROJECTION) return
        if (resultCode != RESULT_OK || data == null) {
            updateAudioUi(false, "屏幕共享授权已取消")
            return
        }
        updateAudioUi(false, "正在启动系统音频采集…", pending = true)
        AudioProjectionService.startWhenReady(this, onReady = {
            if (isFinishing || isDestroyed) {
                AudioProjectionService.stop(this)
                return@startWhenReady
            }
            try {
                val manager = getSystemService(MediaProjectionManager::class.java)
                val activeProjection = manager.getMediaProjection(resultCode, data)
                    ?: throw IllegalStateException("系统未返回屏幕共享会话")
                projection = activeProjection
                val source = AndroidPlaybackAudioCapture(activeProjection)
                audioSource = source
                source.start(
                    onFeatures = { features -> if (audioSource === source) {
                        renderer.submitAudio(features)
                    } },
                    onState = { active, message ->
                        if (audioSource === source) {
                            if (active) renderer.setAudioEnabled(true)
                            else {
                                audioSource = null
                                projection = null
                                renderer.setAudioEnabled(false)
                                AudioProjectionService.stop(this)
                            }
                            updateAudioUi(active, message)
                        }
                    }
                )
            } catch (error: RuntimeException) {
                projection?.let { runCatching { it.stop() } }
                projection = null
                audioSource = null
                AudioProjectionService.stop(this)
                updateAudioUi(false, error.message ?: "系统音频初始化失败")
            }
        }, onError = { message ->
            AudioProjectionService.stop(this)
            updateAudioUi(false, message)
        })
    }

    @Deprecated("Uses the platform runtime permission callback")
    override fun onRequestPermissionsResult(requestCode:Int,permissions:Array<out String>,grantResults:IntArray) {
        super.onRequestPermissionsResult(requestCode,permissions,grantResults)
        if (requestCode != REQUEST_RECORD_AUDIO || !permissionFlowPending) return
        permissionFlowPending = false
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) launchProjectionConsent()
        else updateAudioUi(false, "需要录音权限才能分析系统播放音频")
    }

    private fun stopAudioCapture(message:String) {
        val source = audioSource
        audioSource = null
        source?.stop()
        projection?.let { runCatching { it.stop() } }
        projection = null
        renderer.setAudioEnabled(false)
        AudioProjectionService.stop(this)
        updateAudioUi(false, message)
    }

    private fun updateAudioUi(enabled:Boolean,message:String,pending:Boolean = false) {
        permissionFlowPending = pending
        audioMessage = message
        audioButton.isEnabled = !pending && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
        audioButton.isSelected = enabled
        audioButton.setImageResource(if (enabled) R.drawable.ic_stop else R.drawable.ic_play)
        audioButton.alpha = if (audioButton.isEnabled) 1f else 0.4f
        audioButton.imageTintList = android.content.res.ColorStateList.valueOf(if (enabled) cyan else Color.WHITE)
        (audioButton.background as android.graphics.drawable.GradientDrawable).setColor(
            if (enabled) Color.argb(64,80,160,170) else Color.TRANSPARENT)
        audioButton.contentDescription = when {
            pending -> "音乐律动，等待授权"
            Build.VERSION.SDK_INT < Build.VERSION_CODES.Q -> "音乐律动，需要 Android 10 或更新版本"
            enabled -> "音乐律动已开启，点击关闭"
            else -> "音乐律动已关闭，点击启用"
        }
        sensitivityControl?.isEnabled = enabled
        audioButton.contentDescription = "${audioButton.contentDescription}，$message"
    }

    override fun onKeyDown(keyCode:Int,event:KeyEvent):Boolean {
        val step = when (keyCode) {
            KeyEvent.KEYCODE_DPAD_UP -> -1
            KeyEvent.KEYCODE_DPAD_DOWN -> 1
            else -> return super.onKeyDown(keyCode,event)
        }
        val count = EffectCatalog.all.size
        renderer.selectEffect((renderer.effectIndex+step+count)%count)
        return true
    }

    override fun onResume() { super.onResume(); if (::renderer.isInitialized) renderer.setActive(true) }
    override fun onPause() { if (::renderer.isInitialized) renderer.setActive(false); super.onPause() }
    override fun onSaveInstanceState(out:Bundle) { renderer.save(out); super.onSaveInstanceState(out) }
    override fun onDestroy() { settingsHandler.removeCallbacks(hideSettings);settingsPopup?.dismiss(); if (::renderer.isInitialized) { stopAudioCapture("音频律动已关闭"); renderer.close() }; super.onDestroy() }

    private companion object {
        const val REQUEST_RECORD_AUDIO = 501
        const val REQUEST_PROJECTION = 502
    }
}

/** Track the whole panel, including its child controls, as one hover region. */
private class HoverSettingsLayout(context:android.content.Context):LinearLayout(context) {
    var onHoverChanged:((Boolean)->Unit)? = null
    var onTouchStarted:((Boolean)->Unit)? = null
    override fun dispatchHoverEvent(event:MotionEvent):Boolean {
        when(event.actionMasked) {
            MotionEvent.ACTION_HOVER_ENTER,MotionEvent.ACTION_HOVER_MOVE -> onHoverChanged?.invoke(true)
            MotionEvent.ACTION_HOVER_EXIT -> onHoverChanged?.invoke(false)
        }
        return super.dispatchHoverEvent(event)
    }
    override fun dispatchTouchEvent(event:MotionEvent):Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN) onTouchStarted?.invoke(event.isFromSource(InputDevice.SOURCE_MOUSE))
        return super.dispatchTouchEvent(event)
    }
}
