package com.swmansion.enriched.markdown

import android.app.Activity
import android.text.Spannable
import android.util.TypedValue
import android.view.View
import android.view.animation.ScaleAnimation
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.swmansion.enriched.markdown.spoiler.SpoilerOverlayDrawer
import com.swmansion.enriched.markdown.spoiler.SpoilerOverlayMode
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.render
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleConfig
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.spoiler
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.util.ReflectionHelpers

/**
 * Animating a particle spoiler redraws its whole text view every frame, so the frame loop runs only
 * while an animated slice is on screen, and starts again when one comes into view.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class SpoilerOffscreenTest {
  private companion object {
    const val WIDTH = 400
    const val SCREEN = 800
  }

  private class Screen(
    val scrollView: ScrollView,
    val textView: TextView,
    val drawer: SpoilerOverlayDrawer,
  ) {
    /** Draws the text view's overlays, as its onDraw does. */
    fun draw() {
      drawer.draw(
        android.graphics.Canvas(
          android.graphics.Bitmap.createBitmap(WIDTH, maxOf(textView.height, 1), android.graphics.Bitmap.Config.ARGB_8888),
        ),
      )
    }

    /** What a window frame does before drawing: the drawer's listener checks what is shown. */
    fun preDraw() {
      scrollView.viewTreeObserver.dispatchOnPreDraw()
    }

    val animates: Boolean
      get() = ReflectionHelpers.getField(ReflectionHelpers.getField<Any>(drawer, "animator"), "isFramePending")

    /** Watching the window's frames for an animated slice to come into view. */
    val waitsToBeShown: Boolean
      get() = ReflectionHelpers.getField<Any?>(drawer, "resumeListener") != null
  }

  /**
   * A text view with a particle spoiler, [above] pixels down a scroll view one screen tall; with
   * [wordsBefore] words ahead of it, the spoiler sits that far down a tall text.
   */
  private fun screen(
    above: Int,
    wordsBefore: Int = 0,
    contentScale: Float = 1f,
    contentAnimationScale: Float = 1f,
  ): Screen {
    val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    val style = styleConfig(elements = mapOf("spoiler" to mapOf("color" to 0xFF884422.toInt())))
    val before = "plain " + "word ".repeat(wordsBefore)
    val rendered: Spannable = render(style, paragraph(text(before), spoiler(text("secret")), text(" words")))
    val textView = TextView(activity)
    textView.setTextSize(TypedValue.COMPLEX_UNIT_PX, style.paragraphStyle.fontSize)
    textView.text = rendered
    val content = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
    content.addView(View(activity), LinearLayout.LayoutParams(WIDTH, above))
    content.addView(textView, LinearLayout.LayoutParams(WIDTH, LinearLayout.LayoutParams.WRAP_CONTENT))
    content.addView(View(activity), LinearLayout.LayoutParams(WIDTH, SCREEN * 2))
    content.pivotX = 0f
    content.pivotY = 0f
    content.scaleX = contentScale
    content.scaleY = contentScale
    if (contentAnimationScale != 1f) {
      content.animation =
        ScaleAnimation(1f, contentAnimationScale, 1f, contentAnimationScale).apply {
          duration = 10_000
          fillAfter = true
        }
    }
    val scrollView = ScrollView(activity)
    scrollView.addView(content)
    activity.setContentView(scrollView)
    scrollView.measure(
      View.MeasureSpec.makeMeasureSpec(WIDTH, View.MeasureSpec.EXACTLY),
      View.MeasureSpec.makeMeasureSpec(SCREEN, View.MeasureSpec.EXACTLY),
    )
    scrollView.layout(0, 0, WIDTH, SCREEN)
    val drawer = requireNotNull(SpoilerOverlayDrawer.setupIfNeeded(textView, rendered, null, SpoilerOverlayMode.PARTICLES))
    return Screen(scrollView, textView, drawer)
  }

  @Test
  fun aParticleSpoilerOnScreenKeepsAnimating() {
    val screen = screen(above = 0)
    screen.draw()
    assertTrue(screen.animates)
  }

  @Test
  fun aParticleSpoilerBelowTheScreenStopsItsFrames() {
    val screen = screen(above = SCREEN * 3)
    screen.draw()
    assertFalse(screen.animates)
    assertTrue(screen.waitsToBeShown)

    // Frames of the window while it stays below do not start it.
    screen.preDraw()
    assertTrue(screen.waitsToBeShown)
  }

  @Test
  fun scrollingToAParticleSpoilerStartsItsFramesAgainAndScrollingAwayStopsThem() {
    val screen = screen(above = SCREEN * 3)
    screen.draw()
    assertFalse(screen.animates)

    screen.scrollView.scrollTo(0, SCREEN * 3)
    screen.preDraw()
    // It invalidated the text view and stopped watching: its next draw animates.
    assertFalse(screen.waitsToBeShown)
    screen.draw()
    assertTrue(screen.animates)

    screen.scrollView.scrollTo(0, 0)
    // The frame it asked for draws it off screen again: no further frame.
    ReflectionHelpers.callInstanceMethod<Unit>(ReflectionHelpers.getField<Any>(screen.drawer, "animator"), "stop")
    screen.draw()
    assertFalse(screen.animates)
    assertTrue(screen.waitsToBeShown)
  }

  @Test
  fun aStoppedDrawerNoLongerWatchesForItsSpoilersToBeShown() {
    val screen = screen(above = SCREEN * 3)
    screen.draw()
    screen.drawer.stop()

    assertFalse(screen.waitsToBeShown)
  }

  @Test
  fun aTallTextShownOnlyAboveItsSpoilerStopsItsFrames() {
    val screen = screen(above = 0, wordsBefore = 1500)
    assertTrue(screen.textView.height > SCREEN * 2)
    screen.draw()
    assertFalse(screen.animates)
    assertTrue(screen.waitsToBeShown)
  }

  // Under a scaled view the visible rect is mapped back by an offset only, so any part of the text
  // shown keeps it animating rather than risking a frozen spoiler on screen.
  @Test
  fun aTextUnderAScaledViewAnimatesWhileAnyOfItIsShown() {
    val screen = screen(above = 0, wordsBefore = 1500, contentScale = 0.5f)
    screen.draw()
    assertTrue(screen.animates)
  }

  // A view Animation scales by its own matrix, leaving the scale properties alone: it is treated as a
  // scaled view.
  @Test
  fun aTextUnderAViewAnimationAnimatesWhileAnyOfItIsShown() {
    val screen = screen(above = 0, wordsBefore = 1500, contentAnimationScale = 0.5f)
    screen.draw()
    assertTrue(screen.animates)
  }
}
