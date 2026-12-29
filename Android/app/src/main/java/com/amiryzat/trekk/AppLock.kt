package com.amiryzat.trekk

import android.app.Activity
import android.app.Dialog
import android.app.KeyguardManager
import android.content.Context
import android.content.res.ColorStateList
import com.amiryzat.trekk.ui.Accent
import com.amiryzat.trekk.ui.Palette
import android.os.SystemClock
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.ComponentDialog
import androidx.activity.addCallback
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.toArgb
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner

/** Whether Trekk is locked. Local to this phone. Only the screen is locked: bank alerts are still logged. */
object AppLock {
    private const val onKey = "trekk.appLock"
    private const val delayKey = "trekk.appLock.delay"
    /** Taking a receipt photo or picking a file is part of using Trekk. */
    private const val tripMs = 60_000L

    var on by mutableStateOf(false); private set
    var locked by mutableStateOf(false); private set
    /** How long Trekk may be away before it locks. */
    var delayMs by mutableLongStateOf(0); private set
    private var loaded = false
    /** When it left, and for how long that is fine. Not the clock's time, which can be changed. */
    private var left: Pair<Long, Long>? = null
    /** Trekk itself opened the camera, a picker or the unlock page. */
    internal var trip = false
    /** Asked since Trekk came back: closing the unlock page must not open it again. */
    internal var asked = false
    internal var asking = false

    private fun prefs(context: Context) = context.getSharedPreferences("trekk", Context.MODE_PRIVATE)
    fun isOn(context: Context) = prefs(context).getBoolean(onKey, false)

    internal fun load(context: Context) {
        if (loaded) return
        loaded = true
        on = isOn(context); locked = on
        delayMs = prefs(context).getLong(delayKey, 0)
    }

    fun set(activity: Activity, to: Boolean) {
        prefs(activity).edit().putBoolean(onKey, to).apply()
        on = to; locked = false
        secure(activity)
        SpendingWidget.update(activity)
    }

    fun setDelay(context: Context, ms: Long) { prefs(context).edit().putLong(delayKey, ms).apply(); delayMs = ms }

    /** Hides Trekk in the recent apps. Android then blocks screenshots of it too. */
    internal fun secure(activity: Activity) = if (on) activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE) else activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)

    internal fun leave() {
        if (!asking) asked = false
        val allowed = if (trip) maxOf(delayMs, tripMs) else delayMs
        if (allowed == 0L) locked = true else if (!locked) left = SystemClock.elapsedRealtime() to allowed
    }

    internal fun comeBack() {
        left?.let { (at, allowed) -> if (on && SystemClock.elapsedRealtime() - at >= allowed) locked = true }
        left = null
    }

    internal fun unlocked() { locked = false }

    /** Android's own unlock page, or null when the phone has no PIN, pattern or password. */
    @Suppress("DEPRECATION")
    fun check(context: Context, title: String) = context.getSystemService(KeyguardManager::class.java).createConfirmDeviceCredentialIntent(title, "Confirm it's you")
}

/**
 * Draws the lock. A dialog of its own goes on top of everything Trekk shows, open dialogs included, and what was typed below
 * stays. It is put up while leaving, so nothing can flash when Trekk comes back.
 */
class LockScreen(private val activity: ComponentActivity) : DefaultLifecycleObserver {
    private var cover: Dialog? = null
    private var lockedViews = emptyList<View>()
    private val unlock = activity.registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        AppLock.asking = false
        if (it.resultCode == Activity.RESULT_OK) open()
    }

    init {
        AppLock.load(activity)
        AppLock.secure(activity)
        activity.lifecycle.addObserver(this)
    }

    override fun onStart(owner: LifecycleOwner) { AppLock.comeBack(); if (AppLock.locked) cover() else uncover() }
    override fun onResume(owner: LifecycleOwner) { AppLock.trip = false; if (!AppLock.locked) uncover() else if (!AppLock.asked) ask() }
    override fun onStop(owner: LifecycleOwner) { if (AppLock.on) { AppLock.leave(); cover() } }
    override fun onDestroy(owner: LifecycleOwner) = uncover()

    private fun open() { AppLock.unlocked(); uncover() }

    private fun ask() {
        AppLock.asked = true
        // Without a screen lock nothing could ever open it again.
        val check = AppLock.check(activity, "Unlock Trekk") ?: return open()
        AppLock.asking = true
        unlock.launch(check)
    }

    private fun cover() {
        if (activity.isFinishing || activity.isDestroyed) return
        val dialog = cover ?: build().also { cover = it }
        lockedViews.forEach { it.visibility = if (AppLock.locked) View.VISIBLE else View.GONE }
        if (!dialog.isShowing) dialog.show()
    }

    private fun uncover() { cover?.dismiss(); cover = null }

    // Plain views: Compose doesn't draw while an activity is stopping.
    private fun build(): Dialog {
        val dark = activity.getSharedPreferences("trekk", Context.MODE_PRIVATE).getString("trekk.appearance", "dark") != "light"
        val colors = Palette(dark, accent = Accent.read(activity))
        val dp = activity.resources.displayMetrics.density
        val label = TextView(activity).apply {
            text = "Trekk is locked"; textSize = 20f; gravity = Gravity.CENTER; setPadding(0, (20 * dp).toInt(), 0, (20 * dp).toInt())
            setTextColor(colors.text.toArgb())
        }
        val button = Button(activity).apply {
            text = "Unlock"; textSize = 17f; isAllCaps = false
            setTextColor(colors.onAction.toArgb())
            setBackgroundResource(R.drawable.widget_add)
            backgroundTintList = ColorStateList.valueOf(colors.actionFill.toArgb())
            setPadding((36 * dp).toInt(), (12 * dp).toInt(), (36 * dp).toInt(), (12 * dp).toInt())
            setOnClickListener { if (!AppLock.asking) ask() }
        }
        lockedViews = listOf(label, button)
        val wrap = LinearLayout.LayoutParams.WRAP_CONTENT
        val content = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER
            setBackgroundColor(colors.canvas.toArgb())
            addView(ImageView(activity).apply { setImageResource(R.drawable.ic_trekk); setColorFilter(colors.text.toArgb()) }, LinearLayout.LayoutParams((56 * dp).toInt(), (56 * dp).toInt()))
            addView(label, LinearLayout.LayoutParams(wrap, wrap)); addView(button, LinearLayout.LayoutParams(wrap, wrap))
        }
        return object : ComponentDialog(activity, if (colors.dark) android.R.style.Theme_Material_NoActionBar else android.R.style.Theme_Material_Light_NoActionBar) {
            override fun onWindowFocusChanged(hasFocus: Boolean) {
                super.onWindowFocusChanged(hasFocus)
                // Something Trekk opened meanwhile, such as an error, went on top: a new lock goes above it.
                if (!hasFocus && cover === this && AppLock.locked && !AppLock.asking && activity.lifecycle.currentState == Lifecycle.State.RESUMED) {
                    cover = null; cover(); dismiss()
                }
            }
        }.apply { setCancelable(false); onBackPressedDispatcher.addCallback { activity.moveTaskToBack(true) }; setContentView(content); window?.setWindowAnimations(0) }
    }
}
