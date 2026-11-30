package com.markshawn.melo

import android.content.Context
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView

/**
 * 桌面歌词原生覆盖层：用 Application Context 通过 WindowManager 添加系统级浮窗。
 *
 * 前后台共用同一个浮窗，离开 APP 后仍持续显示；样式为圆角药丸，
 * 尽量贴近 APP 内的歌词胶囊。移植自 1/melo 的 DesktopLyricOverlay。
 */
class DesktopLyricOverlay private constructor(context: Context) {
    private val appContext = context.applicationContext
    private var windowManager: WindowManager? = null
    private var rootView: LinearLayout? = null
    private var lyricView: TextView? = null
    private var translationView: TextView? = null
    private var layoutParams: WindowManager.LayoutParams? = null
    private var isShowing = false

    /** 是否可拖拽（对应设置里的「位置调整」开关）。 */
    private var draggable = false

    private var posX = 0f
    private var posY = 0f

    private val density: Float get() = appContext.resources.displayMetrics.density
    private fun dp(value: Float): Int = (value * density).toInt()

    /** 状态栏高度（像素），用于上边界避开状态栏。 */
    private val statusBarHeight: Int by lazy {
        val resId = appContext.resources.getIdentifier("status_bar_height", "dimen", "android")
        if (resId > 0) appContext.resources.getDimensionPixelSize(resId) else dp(24f)
    }

    fun show() {
        if (isShowing) return

        windowManager = appContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager

        // 圆角药丸背景（半透明黑），对标 APP 内歌词胶囊。
        val pillBackground = GradientDrawable().apply {
            setColor(Color.argb(110, 0, 0, 0))
            cornerRadius = dp(28f).toFloat()
        }

        val root = LinearLayout(appContext).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            background = pillBackground
            setPadding(dp(20f), dp(8f), dp(20f), dp(8f))
            setOnTouchListener(OverlayTouchListener())
        }

        val lyric = TextView(appContext).apply {
            text = ""
            setTextColor(Color.WHITE)
            textSize = 18f
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            maxLines = 2
            ellipsize = android.text.TextUtils.TruncateAt.END
        }

        val translation = TextView(appContext).apply {
            text = ""
            setTextColor(Color.WHITE)
            textSize = 14f
            gravity = Gravity.CENTER
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
            visibility = View.GONE
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT,
            ).apply { topMargin = dp(4f) }
        }

        root.addView(lyric)
        root.addView(translation)

        rootView = root
        lyricView = lyric
        translationView = translation

        // 药丸宽度 = 屏幕宽 - 两侧各 16dp 边距，水平居中。
        val screenWidth = appContext.resources.displayMetrics.widthPixels
        val overlayWidth = screenWidth - dp(32f)

        val lp = WindowManager.LayoutParams(
            overlayWidth,
            WindowManager.LayoutParams.WRAP_CONTENT,
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O)
                WindowManager.LayoutParams.TYPE_SYSTEM_ALERT
            else
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            layoutFlags(),
            PixelFormat.TRANSPARENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = if (posX == 0f) dp(16f) else posX.toInt()
            // 初始位置：状态栏下方屏幕高度 10% 处。
            if (posY == 0f) {
                val screenHeight = appContext.resources.displayMetrics.heightPixels
                posY = (screenHeight * 0.1f).toInt()
                    .coerceAtLeast(statusBarHeight + dp(8f))
                    .toFloat()
            }
            y = posY.toInt()
        }
        posX = lp.x.toFloat()
        layoutParams = lp

        try {
            windowManager?.addView(root, lp)
            isShowing = true
        } catch (_: SecurityException) {
            // 没有悬浮窗权限：保持未显示，等回到前台后重试。
        } catch (_: Exception) {
            // 其它窗口异常同样静默，避免影响播放。
        }
    }

    fun hide() {
        if (!isShowing) return
        try {
            windowManager?.removeView(rootView)
        } catch (_: Exception) {
        }
        rootView = null
        lyricView = null
        translationView = null
        windowManager = null
        layoutParams = null
        isShowing = false
    }

    fun updateLyric(text: String, translation: String) {
        lyricView?.text = text
        translationView?.let { view ->
            if (translation.isNotEmpty()) {
                view.text = translation
                view.visibility = View.VISIBLE
            } else {
                view.text = ""
                view.visibility = View.GONE
            }
        }
    }

    fun updatePosition(x: Float, y: Float) {
        // x 保持药丸原有横向边距，只接受纵向偏移；y 钳制在屏幕内。
        posY = clampY(y)
        layoutParams?.let { lp ->
            lp.y = posY.toInt()
            try {
                windowManager?.updateViewLayout(rootView, lp)
            } catch (_: Exception) {
            }
        }
    }

    /** 将纵向偏移钳制在 [状态栏高度, 屏幕高 - 浮窗高] 区间内。 */
    private fun clampY(y: Float): Float {
        val screenHeight = appContext.resources.displayMetrics.heightPixels
        val viewHeight = rootView?.height?.takeIf { it > 0 }
            ?: rootView?.let { view ->
                // 尚未布局完成时手动 measure。
                val widthSpec = View.MeasureSpec.makeMeasureSpec(
                    appContext.resources.displayMetrics.widthPixels - dp(32f),
                    View.MeasureSpec.EXACTLY,
                )
                val heightSpec = View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED)
                view.measure(widthSpec, heightSpec)
                view.measuredHeight
            } ?: 0
        val minY = statusBarHeight + dp(8f)
        val maxY = (screenHeight - viewHeight).coerceAtLeast(minY)
        return y.coerceIn(minY.toFloat(), maxY.toFloat())
    }

    /** 设置是否可拖拽：不可拖拽时让触摸穿透到下层。 */
    fun setDraggable(value: Boolean) {
        draggable = value
        layoutParams?.let { lp ->
            lp.flags = layoutFlags()
            try {
                windowManager?.updateViewLayout(rootView, lp)
            } catch (_: Exception) {
            }
        }
    }

    private fun layoutFlags(): Int {
        var flags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
        if (!draggable) {
            // 不可拖拽 → 触摸穿透到下层内容。
            flags = flags or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        }
        return flags
    }

    private inner class OverlayTouchListener : View.OnTouchListener {
        private var startRawY = 0f
        private var initialY = 0f

        override fun onTouch(v: View?, event: MotionEvent?): Boolean {
            event ?: return false
            if (!draggable) return false
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    startRawY = event.rawY
                    initialY = posY
                }
                MotionEvent.ACTION_MOVE -> {
                    val dy = event.rawY - startRawY
                    updatePosition(posX, (initialY + dy).coerceAtLeast(0f))
                }
            }
            return true
        }
    }

    companion object {
        @Volatile
        private var instance: DesktopLyricOverlay? = null

        /** 进程内单例：Activity 重建后继续复用同一个浮窗，避免出现重复窗口。 */
        fun getInstance(context: Context): DesktopLyricOverlay {
            return instance ?: synchronized(this) {
                instance ?: DesktopLyricOverlay(context).also { instance = it }
            }
        }
    }
}
