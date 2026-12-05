package com.toolbox.app.autoclick

import android.annotation.SuppressLint
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.res.Resources
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.toolbox.app.overlay.OverlayBall
import com.toolbox.app.overlay.OverlayBallView
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs
import kotlin.random.Random

/**
 * 自动点击的悬浮控制面板 + 动作调度。
 *
 * 启动后面板处于「待开始」，用户先切到目标应用再点面板上的「开始」，
 * 避免刚启动就在 XMtools 自己界面里乱点。所有手势由
 * [AutoClickAccessibilityService] 发出，本服务只管循环、间隔与随机延迟。
 *
 * 「取点」是本服务的一部分：点它之后临时铺一层全屏透明窗口，用户在目标界面
 * 上点哪里就把哪里换算成百分比，直接追加成一个点击动作，并把坐标回传给
 * Flutter（页面存盘、列表同步刷新）。
 */
class AutoClickService : Service() {

    data class Step(
        val id: String,
        val type: String,
        val x: Double,
        val y: Double,
        val x2: Double,
        val y2: Double,
        val durationMs: Long,
    )

    private data class Config(
        val steps: List<Step>,
        val intervalMs: Long,
        val randomDelayMs: Int,
        val repeat: Int,
        val showPoints: Boolean,
    )

    companion object {
        private const val STATUS_IDLE = 0xFF9AA0A6.toInt()
        private const val STATUS_RUNNING = 0xFF4CAF50.toInt()
        private const val STATUS_ERROR = 0xFFF44336.toInt()
        private const val PANEL_BG = 0xE81E2128.toInt()

        @Volatile
        private var instance: AutoClickService? = null

        @Volatile
        private var pendingConfig: Config? = null

        /** 由 MainActivity 注入，用来把取点结果回传给 Flutter。 */
        @Volatile
        var channel: MethodChannel? = null

        val isShowing: Boolean get() = instance != null
        val isRunning: Boolean get() = instance?.running == true

        fun start(context: Context, raw: Map<String, Any?>): Boolean {
            if (!Settings.canDrawOverlays(context)) return false
            pendingConfig = parseConfig(raw)
            val existing = instance
            if (existing != null) {
                existing.applyConfig(pendingConfig!!)
                return true
            }
            return try {
                context.startService(Intent(context, AutoClickService::class.java))
                true
            } catch (_: Exception) {
                false
            }
        }

        /** 面板在屏时热更新动作序列：不改变运行状态，也不重开窗口。 */
        fun update(raw: Map<String, Any?>): Boolean {
            val service = instance ?: return false
            val config = parseConfig(raw)
            pendingConfig = config
            service.applyConfig(config)
            return true
        }

        fun stop(context: Context) {
            instance?.shutdown()
            try {
                context.stopService(Intent(context, AutoClickService::class.java))
            } catch (_: Exception) {
            }
        }

        @Suppress("UNCHECKED_CAST")
        private fun parseConfig(raw: Map<String, Any?>): Config {
            val actions = raw["actions"] as? List<*> ?: emptyList<Any>()
            val steps = actions.mapNotNull { item ->
                val m = item as? Map<*, *> ?: return@mapNotNull null
                Step(
                    id = (m["id"] as? String) ?: "",
                    type = (m["type"] as? String) ?: "tap",
                    x = (m["x"] as? Number)?.toDouble() ?: 50.0,
                    y = (m["y"] as? Number)?.toDouble() ?: 50.0,
                    x2 = (m["x2"] as? Number)?.toDouble() ?: 50.0,
                    y2 = (m["y2"] as? Number)?.toDouble() ?: 50.0,
                    durationMs = (m["durationMs"] as? Number)?.toLong() ?: 100L,
                )
            }
            return Config(
                steps = steps,
                intervalMs = ((raw["intervalMs"] as? Number)?.toLong() ?: 500L)
                    .coerceIn(50L, 60_000L),
                randomDelayMs = ((raw["randomDelayMs"] as? Number)?.toInt() ?: 0)
                    .coerceIn(0, 60_000),
                repeat = ((raw["repeat"] as? Number)?.toInt() ?: 0)
                    .coerceIn(0, 9999),
                showPoints = raw["showPoints"] as? Boolean ?: false,
            )
        }
    }

    private lateinit var windowManager: WindowManager
    private var panel: View? = null
    private var panelLp: WindowManager.LayoutParams? = null
    private var statusView: TextView? = null
    private var statusDot: View? = null
    private var toggleView: TextView? = null
    private var pickView: View? = null
    private var listView: View? = null
    private var pointsView: View? = null
    private var pointButtonView: TextView? = null
    private var ball: OverlayBall? = null
    private var minimized = false
    private val handler = Handler(Looper.getMainLooper())
    private val random = Random.Default

    private var config: Config = Config(emptyList(), 500L, 0, 0, false)
    private var running = false
    private var stepIndex = 0
    private var round = 0

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        instance = this
        pendingConfig?.let { config = it }
        addPanel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        pendingConfig?.let { applyConfig(it) }
        return START_STICKY
    }

    private fun applyConfig(next: Config) {
        config = next
        // 运行中换配置从第一步重新开始，避免下标越界。
        stepIndex = 0
        round = 0
        refreshOverlays()
        if (running) {
            handler.removeCallbacks(tick)
            handler.post(tick)
        } else {
            updatePanel()
        }
    }

    private fun dp(value: Int): Int =
        (value * resources.displayMetrics.density).toInt()

    @SuppressLint("ClickableViewAccessibility", "SetTextI18n")
    private fun addPanel() {
        if (panel != null) return

        // 色点表明状态：灰=待开始、绿=运行中、红=错误；旁边数字是轮次，待开始显示 0。
        val dot = View(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(7), dp(7)).apply {
                rightMargin = dp(5)
            }
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(STATUS_IDLE)
            }
        }
        val status = TextView(this).apply {
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            text = "0"
            maxLines = 1
            ellipsize = android.text.TextUtils.TruncateAt.END
        }
        val statusBox = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(dot)
            addView(status)
        }
        // 左侧双下箭头 = 收起到边缘小球；只留图标不占底色。
        val hide = iconButton("⇩", Color.WHITE, dp(26), withBackground = false) {
            minimizeToBall()
        }
        val pick = iconButton("⊕", Color.argb(46, 255, 255, 255), dp(30)) {
            startPick()
        }
        val listButton = iconButton("☰", Color.argb(46, 255, 255, 255), dp(30)) {
            toggleList()
        }
        val pointButton = iconButton("◎", Color.argb(46, 255, 255, 255), dp(30)) {
            togglePoints()
        }
        val toggle = iconButton("▶", Color.rgb(58, 116, 214), dp(32)) {
            toggleRunning()
        }
        val close = iconButton("×", Color.argb(28, 255, 255, 255), dp(26)) {
            shutdown()
        }
        // 图标按钮统一 30dp 高，面板压到一行，横屏也只占一小条。
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply {
                setColor(PANEL_BG)
                cornerRadius = dp(10).toFloat()
            }
            setPadding(dp(6), dp(4), dp(4), dp(4))
            addView(hide)
            addView(statusBox, LinearLayout.LayoutParams(0, -2, 1f))
            addView(pick)
            addView(listButton)
            addView(pointButton)
            addView(toggle)
            addView(close)
            // 视图本身要吃掉 DOWN，否则后续 MOVE 不会送到这里，面板就拖不动了。
            isClickable = true
        }

        val lp = panelParams().apply {
            x = dp(12)
            y = dp(80)
            width = dp(240)
        }

        // 拖动：超过阈值才算移动；主面板移动后列表跟随，保持「下拉」关系。
        var downX = 0f
        var downY = 0f
        var startX = 0
        var startY = 0
        var moved = false
        root.setOnTouchListener { _, event ->
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    downX = event.rawX
                    downY = event.rawY
                    startX = lp.x
                    startY = lp.y
                    moved = false
                    false
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (event.rawX - downX).toInt()
                    val dy = (event.rawY - downY).toInt()
                    if (abs(dx) > 8 || abs(dy) > 8) {
                        moved = true
                        lp.x = startX + dx
                        lp.y = startY + dy
                        try {
                            windowManager.updateViewLayout(root, lp)
                        } catch (_: Exception) {
                        }
                        positionListBelowPanel()
                        true
                    } else {
                        false
                    }
                }
                MotionEvent.ACTION_UP -> moved
                else -> false
            }
        }

        try {
            windowManager.addView(root, lp)
            panel = root
            panelLp = lp
            statusView = status
            statusDot = dot
            toggleView = toggle
            pointButtonView = pointButton
            updatePanel()
            if (config.showPoints) togglePoints()
        } catch (_: Exception) {
            // 部分 ROM 会在 addView 时直接抛异常。
            shutdown()
        }
    }

    private fun iconButton(
        glyph: String,
        color: Int,
        width: Int,
        withBackground: Boolean = true,
        onClick: () -> Unit,
    ): TextView = TextView(this).apply {
        text = glyph
        setTextColor(Color.WHITE)
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
        typeface = Typeface.DEFAULT_BOLD
        gravity = Gravity.CENTER
        minWidth = width
        minimumWidth = width
        setPadding(dp(3), 0, dp(3), 0)
        layoutParams = LinearLayout.LayoutParams(-2, dp(30)).apply {
            leftMargin = dp(2)
        }
        if (withBackground) {
            background = GradientDrawable().apply {
                setColor(color)
                cornerRadius = dp(6).toFloat()
            }
        }
        isClickable = true
        setOnClickListener { onClick() }
    }

    private fun panelParams(): WindowManager.LayoutParams = WindowManager.LayoutParams(
        WindowManager.LayoutParams.WRAP_CONTENT,
        WindowManager.LayoutParams.WRAP_CONTENT,
        overlayType(),
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
        PixelFormat.TRANSLUCENT,
    ).apply { gravity = Gravity.TOP or Gravity.START }

    // ---------- 悬浮窗列表 ----------

    /** 展开 / 收起步骤列表；列表里可删除、长按拖动排序。 */
    @SuppressLint("ClickableViewAccessibility", "SetTextI18n")
    private fun toggleList() {
        if (listView != null) {
            closeList()
            return
        }
        val scroll = ScrollView(this).apply {
            // 与主面板同色、上沿方角，展开后像面板向下延伸的一块。
            background = GradientDrawable().apply {
                setColor(PANEL_BG)
                cornerRadii = floatArrayOf(
                    0f, 0f, 0f, 0f,
                    dp(10).toFloat(), dp(10).toFloat(),
                    dp(10).toFloat(), dp(10).toFloat(),
                )
            }
            isClickable = true
        }
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(6), dp(6), dp(6), dp(6))
        }
        scroll.addView(
            container,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
            ),
        )
        renderStepList(container)
        val lp = overlayLp()
        applyListPosition(lp)
        try {
            windowManager.addView(scroll, lp)
            listView = scroll
        } catch (_: Exception) {
        }
    }

    /** 列表锚在主面板正下方；主面板被拖动时实时跟随。 */
    private fun positionListBelowPanel() {
        val view = listView ?: return
        val lp = view.layoutParams as? WindowManager.LayoutParams ?: return
        applyListPosition(lp)
        try {
            windowManager.updateViewLayout(view, lp)
        } catch (_: Exception) {
        }
    }

    /** 列表按主面板实际宽高贴合，拖动后仍保持下拉关系。 */
    private fun applyListPosition(lp: WindowManager.LayoutParams) {
        val base = panelLp
        lp.x = base?.x ?: dp(12)
        lp.y = (base?.y ?: dp(80)) + panelHeight()
        lp.width = panelWidth()
        lp.height = listHeight()
    }

    private fun panelWidth(): Int = panel?.width?.takeIf { it > 0 } ?: dp(240)

    private fun panelHeight(): Int = panel?.height?.takeIf { it > 0 } ?: dp(38)

    /** 横屏友好：最多 4 行高度，且不超过剩余屏幕空间。 */
    private fun listHeight(): Int {
        val screenH = Resources.getSystem().displayMetrics.heightPixels
        val top = (panelLp?.y ?: dp(80)) + panelHeight()
        val available = screenH - top - dp(24)
        return minOf(dp(176), maxOf(dp(72), available))
    }

    private fun closeList() {
        val view = listView ?: return
        listView = null
        try {
            windowManager.removeView(view)
        } catch (_: Exception) {
        }
    }

    /** 重建列表行；每次配置变化都整表重绘，保持和 Dart 一致。 */
    @SuppressLint("SetTextI18n")
    private fun renderStepList(container: LinearLayout) {
        container.removeAllViews()
        if (config.steps.isEmpty()) {
            val empty = TextView(this).apply {
                text = "暂无动作，点主面板「取点」添加"
                setTextColor(Color.argb(170, 255, 255, 255))
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                setPadding(dp(8), dp(14), dp(8), dp(14))
            }
            container.addView(empty)
            return
        }
        for (index in config.steps.indices) {
            val step = config.steps[index]
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(dp(4), dp(6), dp(4), dp(6))
                background = GradientDrawable().apply {
                    setColor(Color.argb(40, 255, 255, 255))
                    cornerRadius = dp(10).toFloat()
                }
                tag = step.id
            }
            val label = TextView(this).apply {
                text = "${index + 1}. ${stepLabel(step)}"
                setTextColor(Color.WHITE)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                maxLines = 1
                ellipsize = android.text.TextUtils.TruncateAt.END
            }
            val delete = TextView(this).apply {
                text = "×"
                setTextColor(Color.argb(230, 255, 150, 150))
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
                gravity = Gravity.CENTER
                setPadding(dp(8), 0, dp(4), 0)
                isClickable = true
                setOnClickListener { deleteStep(step.id) }
            }
            row.addView(
                label,
                LinearLayout.LayoutParams(0, -2, 1f),
            )
            row.addView(delete)
            container.addView(
                row,
                LinearLayout.LayoutParams(-1, -2).apply {
                    bottomMargin = dp(4)
                },
            )
        }
    }

    @SuppressLint("SetTextI18n")
    private fun stepLabel(step: Step): String = when (step.type) {
        "tap" -> "点击 ${step.x.toInt()}%,${step.y.toInt()}%"
        "swipe" -> "滑动 ${step.x.toInt()}%,${step.y.toInt()}%"
        "back" -> "返回"
        "wait" -> "等待 ${step.durationMs}ms"
        else -> step.type
    }

    /** 悬浮窗里删除一步：只回传 id 顺序，由 Dart 落盘后热更新整表。 */
    private fun deleteStep(id: String) {
        emitActions(config.steps.filter { it.id != id }.map { it.id })
    }

    /** 拖动排序：把 [from] 行的 id 移到 [to] 行位置后回传 Dart。 */
    private fun moveStep(from: Int, to: Int) {
        if (from == to || from !in config.steps.indices || to !in config.steps.indices) {
            return
        }
        val ids = config.steps.map { it.id }.toMutableList()
        ids.add(to, ids.removeAt(from))
        emitActions(ids)
    }

    private fun emitActions(ids: List<String>) {
        try {
            channel?.invokeMethod(
                "onActionsChanged",
                mapOf("ids" to ids),
            )
        } catch (_: Exception) {
        }
    }

    private fun overlayLp(): WindowManager.LayoutParams = WindowManager.LayoutParams(
        WindowManager.LayoutParams.WRAP_CONTENT,
        WindowManager.LayoutParams.WRAP_CONTENT,
        overlayType(),
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
        PixelFormat.TRANSLUCENT,
    ).apply { gravity = Gravity.TOP or Gravity.START }

    // ---------- 屏幕点位 ----------

    /** 切换点位标记；开启时铺一层不可点击的全屏窗口，画圆圈 + 序号。 */
    private fun togglePoints() {
        if (pointsView != null) {
            closePoints()
            return
        }
        val marker = PointMarkerView(this, config.steps)
        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            overlayType(),
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT,
        ).apply { gravity = Gravity.TOP or Gravity.START }
        try {
            windowManager.addView(marker, lp)
            pointsView = marker
            pointButtonView?.text = "◉"
        } catch (_: Exception) {
        }
    }

    private fun closePoints() {
        val view = pointsView ?: return
        pointsView = null
        try {
            windowManager.removeView(view)
        } catch (_: Exception) {
        }
        pointButtonView?.text = "◎"
    }

    /** 配置变化时同步点位层与列表。 */
    private fun refreshOverlays() {
        if (pointsView != null) {
            closePoints()
            togglePoints()
        } else if (config.showPoints) {
            togglePoints()
        }
        val container = (listView as? ScrollView)?.getChildAt(0) as? LinearLayout
        if (container != null) renderStepList(container)
    }

    // ---------- 取点 ----------

    /**
     * 铺一层全屏透明窗口，下一次点击就当作「要点的位置」。
     *
     * 用的是 `Resources.getSystem()` 的整屏尺寸——和
     * [AutoClickAccessibilityService] 换算百分比时完全一致，取到的点回放不会偏移。
     */
    @SuppressLint("ClickableViewAccessibility", "SetTextI18n")
    private fun startPick() {
        if (pickView != null) return
        if (!AutoClickAccessibilityService.isConnected) {
            setStatus("请先开启无障碍服务", STATUS_ERROR)
            return
        }
        val hint = TextView(this).apply {
            text = "点屏幕取点 · 点这里取消"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            gravity = Gravity.CENTER
            setPadding(dp(14), dp(8), dp(14), dp(8))
            background = GradientDrawable().apply {
                setColor(PANEL_BG)
                cornerRadius = dp(10).toFloat()
            }
            isClickable = true
            setOnClickListener { stopPick() }
        }
        val hintLp = FrameLayout.LayoutParams(-2, -2).apply {
            gravity = Gravity.TOP or Gravity.START
        }
        hint.layoutParams = hintLp
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.argb(28, 0, 0, 0))
            addView(hint, hintLp)
            isClickable = true
        }
        root.setOnTouchListener { _, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_UP -> {
                    val dm = Resources.getSystem().displayMetrics
                    val x = (event.rawX / dm.widthPixels * 100.0)
                        .coerceIn(0.0, 100.0)
                    val y = (event.rawY / dm.heightPixels * 100.0)
                        .coerceIn(0.0, 100.0)
                    stopPick()
                    addPickedPoint(x, y)
                    true
                }
                else -> true
            }
        }
        val lp = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            overlayType(),
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT,
        ).apply { gravity = Gravity.TOP or Gravity.START }
        try {
            windowManager.addView(root, lp)
            pickView = root
            hint.post { placePickHint(hint) }
            setStatus("点屏幕上要点的位置", STATUS_IDLE)
        } catch (_: Exception) {
            pickView = null
        }
    }

    /** 把提示贴在面板正上方；移动面板就能挪走这块可点区域。 */
    private fun placePickHint(hint: TextView) {
        val lp = hint.layoutParams as? FrameLayout.LayoutParams ?: return
        val dm = Resources.getSystem().displayMetrics
        val w = hint.width.takeIf { it > 0 } ?: dp(200)
        val h = hint.height.takeIf { it > 0 } ?: dp(36)
        lp.leftMargin = (panelLp?.x ?: dp(12))
            .coerceIn(0, (dm.widthPixels - w).coerceAtLeast(0))
        lp.topMargin = ((panelLp?.y ?: dp(80)) - h - dp(6)).coerceAtLeast(dp(4))
        hint.layoutParams = lp
    }

    private fun stopPick() {
        val view = pickView ?: return
        pickView = null
        try {
            windowManager.removeView(view)
        } catch (_: Exception) {
        }
        updatePanel()
    }

    /** 把取到的点回传给 Flutter 存盘；Dart 是唯一数据源，热更新会下发完整动作序列。 */
    private fun addPickedPoint(xPct: Double, yPct: Double) {
        setStatus("已取点 ${xPct.toInt()}%, ${yPct.toInt()}%", STATUS_RUNNING)
        try {
            channel?.invokeMethod(
                "onPointPicked",
                mapOf("x" to xPct, "y" to yPct),
            )
        } catch (_: Exception) {
        }
    }

    // ---------- 收起 / 恢复 ----------

    /** 收起到边缘小球：先挂球成功再摘主窗，避免「窗没了球也没有」。 */
    private fun minimizeToBall() {
        val view = panel ?: return
        if (minimized) return
        closeList()
        val prefs = getSharedPreferences("autoclick_ball", Context.MODE_PRIVATE)
        val b = OverlayBall(this, windowManager, prefs, "side", "y").apply {
            onTap = { restoreFromBall() }
        }
        val cx = (panelLp?.x ?: 0) + view.width / 2
        val cy = (panelLp?.y ?: 0) + view.height / 2
        if (b.show(OverlayBallView.Glyph.AUTO_CLICK, cx, cy) != true) return
        ball = b
        minimized = true
        try {
            windowManager.removeView(view)
        } catch (_: Exception) {
        }
    }

    /** 点小球恢复主面板；点位/列表状态保持原样。 */
    private fun restoreFromBall() {
        val view = panel ?: return
        if (!minimized) return
        ball?.hide()
        ball = null
        minimized = false
        try {
            windowManager.addView(view, panelLp)
        } catch (_: Exception) {
        }
    }

    private fun overlayType(): Int = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
    } else {
        WindowManager.LayoutParams.TYPE_PHONE
    }

    // ---------- 运行 ----------

    private fun toggleRunning() {
        if (running) {
            stopExecution()
            return
        }
        if (!AutoClickAccessibilityService.isConnected) {
            setStatus("请先开启无障碍服务", STATUS_ERROR)
            return
        }
        if (config.steps.isEmpty()) {
            setStatus("请先添加动作", STATUS_ERROR)
            return
        }
        if (!AutoClickAccessibilityService.gesturesSupported &&
            config.steps.any { it.type == "tap" || it.type == "swipe" }
        ) {
            setStatus("点击/滑动需要 Android 7.0+", STATUS_ERROR)
            return
        }
        running = true
        stepIndex = 0
        round = 0
        handler.removeCallbacks(tick)
        handler.post(tick)
        updatePanel()
    }

    private fun stopExecution() {
        running = false
        handler.removeCallbacks(tick)
        updatePanel()
    }

    private val tick = object : Runnable {
        override fun run() {
            if (!running) return
            val steps = config.steps
            if (steps.isEmpty()) {
                stopExecution()
                return
            }
            val step = steps[stepIndex]
            execute(step)
            stepIndex++
            if (stepIndex >= steps.size) {
                stepIndex = 0
                round++
                if (config.repeat in 1..round) {
                    stopExecution()
                    return
                }
            }
            val jitter = if (config.randomDelayMs > 0) {
                random.nextInt(config.randomDelayMs + 1).toLong()
            } else {
                0L
            }
            handler.postDelayed(
                this,
                (config.intervalMs + jitter + step.durationMs)
                    .coerceAtLeast(50L)
                    .coerceAtMost(120_000L),
            )
            updatePanel()
        }
    }

    private fun execute(step: Step) {
        when (step.type) {
            "tap" -> AutoClickAccessibilityService.tap(step.x, step.y, step.durationMs)
            "swipe" -> AutoClickAccessibilityService.swipe(
                step.x, step.y, step.x2, step.y2, step.durationMs
            )
            "back" -> AutoClickAccessibilityService.back()
            else -> Unit // wait：只靠上面的延时
        }
    }

    /** 色点表明状态；文字平时只是轮次数字，出错时临时显示提示。 */
    private fun setStatus(text: String, color: Int) {
        statusView?.text = text
        (statusDot?.background as? GradientDrawable)?.setColor(color)
    }

    private fun updatePanel() {
        setStatus(
            when {
                !AutoClickAccessibilityService.isConnected -> "未开启无障碍"
                running -> "${round + 1}"
                else -> "0"
            },
            when {
                !AutoClickAccessibilityService.isConnected -> STATUS_ERROR
                running -> STATUS_RUNNING
                else -> STATUS_IDLE
            },
        )
        toggleView?.text = if (running) "❚❚" else "▶"
    }

    private fun shutdown() {
        stopExecution()
        stopPick()
        closeList()
        closePoints()
        ball?.hide()
        ball = null
        minimized = false
        val view = panel
        if (view != null) {
            try {
                windowManager.removeView(view)
            } catch (_: Exception) {
            }
        }
        panel = null
        panelLp = null
        statusView = null
        statusDot = null
        toggleView = null
        if (instance == this) instance = null
        stopSelf()
    }

    override fun onDestroy() {
        shutdown()
        super.onDestroy()
    }
}
