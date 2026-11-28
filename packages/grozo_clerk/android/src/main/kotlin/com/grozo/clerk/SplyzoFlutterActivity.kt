package com.grozo.clerk

import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.RenderMode

/** Paints artwork with native views while the Flutter engine initializes. */
abstract class SplyzoFlutterActivity : FlutterActivity() {
    private var startupCover: View? = null
    private var flutterReady = false

    // A TextureView lets Android paint the native cover before Flutter's first
    // frame. SurfaceView's first-draw gate would keep the system splash up.
    override fun getRenderMode(): RenderMode = RenderMode.texture

    @Suppress("DEPRECATION")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val artwork = SplyzoStartupDrawable.load(resources, packageName) ?: return
        window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_FULLSCREEN or
            View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or
            View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION or
            View.SYSTEM_UI_FLAG_LAYOUT_STABLE
        if (Build.VERSION.SDK_INT >= 31) {
            splashScreen.setOnExitAnimationListener { it.remove() }
        }
        if (Build.VERSION.SDK_INT >= 30) window.setDecorFitsSystemWindows(false)
        window.setBackgroundDrawable(artwork)
        if (flutterReady) return
        val cover = View(this).apply { background = artwork.getConstantState().newDrawable() }
        startupCover = cover
        addContentView(cover, ViewGroup.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
    }

    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        flutterReady = true
        window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_FULLSCREEN)
        startupCover?.let { (it.parent as? ViewGroup)?.removeView(it) }
        startupCover = null
    }
}
