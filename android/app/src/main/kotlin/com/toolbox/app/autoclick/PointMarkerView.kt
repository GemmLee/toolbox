package com.toolbox.app.autoclick

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.view.View
import kotlin.math.roundToInt

/**
 * 屏幕点位标记层：按配置的百分比坐标，在屏幕上画圆圈 + 序号。
 *
 * 窗口由 [AutoClickService] 以 FLAG_NOT_TOUCHABLE 挂载，只负责显示，不拦截手势。
 * 坐标换算与 AutoClickAccessibilityService.point() 一致，用整屏 displayMetrics。
 */
class PointMarkerView(
    context: Context,
    private val steps: List<AutoClickService.Step>,
) : View(context) {

    private val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        color = Color.argb(220, 255, 255, 255)
        strokeWidth = 2.5f * resources.displayMetrics.density
    }
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL
        color = Color.argb(120, 58, 116, 214)
    }
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        textAlign = Paint.Align.CENTER
        typeface = Typeface.DEFAULT_BOLD
        textSize = 13f * resources.displayMetrics.density
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val dm = resources.displayMetrics
        val radius = 16f * dm.density
        val textOffset = textPaint.descent() - textPaint.ascent()
        var number = 0
        for (step in steps) {
            if (step.type != "tap" && step.type != "swipe") continue
            number++
            val cx = step.x.coerceIn(0.0, 100.0) / 100.0 * width
            val cy = step.y.coerceIn(0.0, 100.0) / 100.0 * height
            canvas.drawCircle(cx.toFloat(), cy.toFloat(), radius, fillPaint)
            canvas.drawCircle(cx.toFloat(), cy.toFloat(), radius, ringPaint)
            val label = number.toString()
            canvas.drawText(
                label,
                cx.toFloat(),
                cy.toFloat() + textOffset / 2f,
                textPaint,
            )
        }
    }
}
