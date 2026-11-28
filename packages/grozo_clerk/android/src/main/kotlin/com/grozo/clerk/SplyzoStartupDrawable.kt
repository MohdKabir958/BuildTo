package com.grozo.clerk

import android.content.res.Resources
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.RectF
import android.graphics.drawable.Drawable

/** Matches Flutter's adaptive splash, extending only the empty upper sky. */
class SplyzoStartupDrawable(private val image: Bitmap) : Drawable() {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)

    override fun draw(canvas: Canvas) {
        val width = image.width.toFloat()
        val height = image.height.toFloat()
        val target = RectF(bounds)
        val scale = target.width() / width
        canvas.save()
        canvas.translate(target.left, target.top)
        if (target.height() >= height * scale) {
            val skyTop = height * 0.20f
            val skyBottom = height * 0.205f
            val topHeight = skyTop * scale
            val bottomTop = target.height() - (height - skyBottom) * scale
            drawRegion(canvas, 0f, skyTop, 0f, topHeight, target.width())
            drawRegion(canvas, skyTop, skyBottom, topHeight, bottomTop, target.width())
            drawRegion(canvas, skyBottom, height, bottomTop, target.height(), target.width())
        } else {
            val imageWidth = width * target.height() / height
            val left = (target.width() - imageWidth) / 2
            canvas.drawBitmap(image, android.graphics.Rect(0, 0, 1, image.height),
                RectF(0f, 0f, left, target.height()), paint)
            canvas.drawBitmap(image, null, RectF(left, 0f, left + imageWidth, target.height()), paint)
            canvas.drawBitmap(image, android.graphics.Rect(image.width - 1, 0, image.width, image.height),
                RectF(left + imageWidth, 0f, target.width(), target.height()), paint)
        }
        canvas.restore()
    }

    private fun drawRegion(canvas: Canvas, top: Float, bottom: Float, targetTop: Float, targetBottom: Float, width: Float) {
        val source = android.graphics.Rect(0, top.toInt(), image.width, bottom.toInt())
        canvas.drawBitmap(image, source, RectF(0f, targetTop, width, targetBottom), paint)
    }

    override fun setAlpha(alpha: Int) { paint.alpha = alpha; invalidateSelf() }
    override fun setColorFilter(colorFilter: ColorFilter?) { paint.colorFilter = colorFilter; invalidateSelf() }
    @Suppress("DEPRECATION")
    override fun getOpacity(): Int = PixelFormat.OPAQUE

    override fun getConstantState(): ConstantState = object : ConstantState() {
        override fun newDrawable(): Drawable = SplyzoStartupDrawable(image)
        override fun getChangingConfigurations(): Int = 0
    }

    companion object {
        fun load(resources: Resources, packageName: String): SplyzoStartupDrawable? {
            val id = resources.getIdentifier("startup_splash", "drawable", packageName)
            if (id == 0) return null
            val options = BitmapFactory.Options().apply { inScaled = false }
            val bitmap = BitmapFactory.decodeResource(resources, id, options) ?: return null
            return SplyzoStartupDrawable(bitmap)
        }
    }
}
