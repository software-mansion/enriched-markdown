package com.swmansion.enriched.markdown

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.RenderNode
import android.text.Spannable
import android.util.TypedValue
import android.view.View
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.swmansion.enriched.markdown.spans.SpoilerSpan
import com.swmansion.enriched.markdown.spoiler.SpoilerOverlayDrawer
import com.swmansion.enriched.markdown.spoiler.SpoilerOverlayMode
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.render
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleConfig
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.spoiler
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.util.ReflectionHelpers

/**
 * On a hardware canvas the animated spoiler slices are recorded into their own RenderNode, so a
 * frame that only animates them records that node again, and the text view keeps its display list.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [33])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class SpoilerLayerFramesTest {
  private companion object {
    const val WIDTH = 400
    const val SCREEN = 800
  }

  /** A parent that counts the window frames its children ask for without redrawing. */
  private class FrameCountingLayout(
    context: android.content.Context,
  ) : FrameLayout(context) {
    var framesRequested = 0

    override fun onDescendantInvalidated(
      child: View,
      target: View,
    ) {
      framesRequested++
      super.onDescendantInvalidated(child, target)
    }
  }

  private class Screen(
    val scrollView: ScrollView,
    val host: FrameCountingLayout,
    val textView: TextView,
    val rendered: Spannable,
    val drawer: SpoilerOverlayDrawer,
  ) {
    /** The text view's onDraw on a hardware canvas: a display list being recorded. */
    fun drawHardware() {
      val node = RenderNode("test")
      node.setPosition(0, 0, WIDTH, maxOf(textView.height, 1))
      val canvas = node.beginRecording()
      try {
        assertTrue(canvas.isHardwareAccelerated)
        drawer.draw(canvas)
      } finally {
        node.endRecording()
      }
      markDrawn()
    }

    /** Marks the text view drawn and clean, as its own draw does; until then an invalidate is moot. */
    fun markDrawn() {
      val dirtyMask = ReflectionHelpers.getStaticField<Int>(View::class.java, "PFLAG_DIRTY_MASK")
      val drawn = ReflectionHelpers.getStaticField<Int>(View::class.java, "PFLAG_DRAWN")
      val flags = ReflectionHelpers.getField<Int>(textView, "mPrivateFlags")
      ReflectionHelpers.setField(textView, "mPrivateFlags", (flags and dirtyMask.inv()) or drawn)
    }

    /** A draw into a bitmap, as a snapshot of the view does. */
    fun drawSoftware() {
      drawer.draw(Canvas(Bitmap.createBitmap(WIDTH, maxOf(textView.height, 1), Bitmap.Config.ARGB_8888)))
    }

    /** The drawer's next animation frame, as the Choreographer runs it. */
    fun frame() {
      // The frame it requested has come: the Choreographer cleared it before calling back.
      val animator = ReflectionHelpers.getField<Any>(drawer, "animator")
      ReflectionHelpers.callInstanceMethod<Unit>(animator, "stop")
      ReflectionHelpers.callInstanceMethod<Unit>(drawer, "onFrame")
    }

    val animates: Boolean
      get() = ReflectionHelpers.getField(ReflectionHelpers.getField<Any>(drawer, "animator"), "isFramePending")

    val layeredSliceCount: Int
      get() = ReflectionHelpers.getField<List<*>>(drawer, "layeredSlices").size

    /** The animated slices' node, as recorded last. */
    val layerHasDisplayList: Boolean
      get() =
        ReflectionHelpers
          .getField<RenderNode>(ReflectionHelpers.getField<Any>(drawer, "animatedLayer"), "node")
          .hasDisplayList()

    val waitsToBeShown: Boolean
      get() = ReflectionHelpers.getField<Any?>(drawer, "resumeListener") != null

    val textViewInvalidated: Boolean
      get() = shadowOf(textView).wasInvalidated()

    fun clearInvalidated() {
      shadowOf(textView).clearWasInvalidated()
      host.framesRequested = 0
    }
  }

  private fun screen(above: Int = 0): Screen {
    val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    val style = styleConfig(elements = mapOf("spoiler" to mapOf("color" to 0xFF884422.toInt())))
    val rendered: Spannable = render(style, paragraph(text("plain "), spoiler(text("secret")), text(" words")))
    val textView = TextView(activity)
    textView.setTextSize(TypedValue.COMPLEX_UNIT_PX, style.paragraphStyle.fontSize)
    textView.text = rendered
    val content = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
    content.addView(View(activity), LinearLayout.LayoutParams(WIDTH, above))
    val host = FrameCountingLayout(activity)
    host.addView(textView, FrameLayout.LayoutParams(WIDTH, FrameLayout.LayoutParams.WRAP_CONTENT))
    content.addView(host, LinearLayout.LayoutParams(WIDTH, LinearLayout.LayoutParams.WRAP_CONTENT))
    content.addView(View(activity), LinearLayout.LayoutParams(WIDTH, SCREEN * 2))
    val scrollView = ScrollView(activity)
    scrollView.addView(content)
    activity.setContentView(scrollView)
    scrollView.measure(
      View.MeasureSpec.makeMeasureSpec(WIDTH, View.MeasureSpec.EXACTLY),
      View.MeasureSpec.makeMeasureSpec(SCREEN, View.MeasureSpec.EXACTLY),
    )
    scrollView.layout(0, 0, WIDTH, SCREEN)
    val drawer = requireNotNull(SpoilerOverlayDrawer.setupIfNeeded(textView, rendered, null, SpoilerOverlayMode.PARTICLES))
    return Screen(scrollView, host, textView, rendered, drawer)
  }

  private fun particleTimeOf(screen: Screen): Long {
    val live = ReflectionHelpers.getField<List<Any>>(screen.drawer, "layeredSlices").first()
    val slice = ReflectionHelpers.getField<Any>(live, "slice")
    return ReflectionHelpers.callInstanceMethod(slice, "getFrameTimeMillis")
  }

  @Test
  fun aHardwareDrawRecordsTheAnimatedSlicesIntoTheirOwnNode() {
    val screen = screen()
    screen.drawHardware()

    assertEquals(1, screen.layeredSliceCount)
    assertTrue(screen.layerHasDisplayList)
    assertTrue(screen.animates)
  }

  @Test
  fun aFrameAnimatesTheSlicesWithoutRedrawingTheTextView() {
    val screen = screen()
    screen.drawHardware()
    val drawnAt = particleTimeOf(screen)
    screen.clearInvalidated()
    org.robolectric.shadows.ShadowSystemClock
      .advanceBy(java.time.Duration.ofMillis(16))

    screen.frame()

    assertFalse(screen.textViewInvalidated)
    // The window draws a frame for the node, and the particles moved on to this frame's time.
    assertEquals(1, screen.host.framesRequested)
    assertNotEquals(drawnAt, particleTimeOf(screen))
    assertTrue(screen.layerHasDisplayList)
    assertTrue(screen.animates)
  }

  @Test
  fun aSoftwareDrawDrawsTheSlicesInPlaceAndFramesRedrawTheTextView() {
    val screen = screen()
    screen.drawSoftware()
    assertEquals(0, screen.layeredSliceCount)
    screen.clearInvalidated()

    screen.frame()

    assertTrue(screen.textViewInvalidated)
  }

  @Test
  fun aFrameAfterTheSpoilerScrolledAwayStopsAndWaitsForItToBeShown() {
    val screen = screen()
    screen.drawHardware()
    screen.scrollView.scrollTo(0, SCREEN * 2)
    screen.clearInvalidated()

    screen.frame()

    assertFalse(screen.textViewInvalidated)
    assertFalse(screen.animates)
    assertTrue(screen.waitsToBeShown)
  }

  @Test
  fun aSwitchedOverlayIsNotDrawnByTheNextFrame() {
    val screen = screen()
    screen.drawHardware()
    screen.drawer.overlayMode = SpoilerOverlayMode.SOLID
    screen.clearInvalidated()

    screen.frame()

    // The old particle overlays are gone: the text view draws whole, with the solid ones.
    assertEquals(0, screen.layeredSliceCount)
    assertTrue(screen.textViewInvalidated)
  }

  @Test
  fun aRevealRedrawsTheTextViewEachFrame() {
    val screen = screen()
    screen.drawHardware()
    val span = screen.rendered.getSpans(0, screen.rendered.length, SpoilerSpan::class.java).first()
    screen.drawer.revealSpan(span) {}
    screen.drawHardware()
    assertEquals(0, screen.layeredSliceCount)
    screen.clearInvalidated()

    screen.frame()

    assertTrue(screen.textViewInvalidated)
  }

  @Test
  fun aStoppedDrawerKeepsNoLayeredSlices() {
    val screen = screen()
    screen.drawHardware()
    screen.drawer.stop()

    assertEquals(0, screen.layeredSliceCount)
    assertFalse(screen.layerHasDisplayList)
  }

  @Test
  fun aFrameOfAHiddenTextViewStopsTheLoopUntilItIsDrawnAgain() {
    val screen = screen()
    screen.drawHardware()
    screen.textView.visibility = View.INVISIBLE
    // Laid out and drawn as it is: hidden, it records nothing.
    screen.markDrawn()
    screen.clearInvalidated()

    screen.frame()

    // Invalidating a hidden view draws nothing, so nothing asks for another frame.
    assertTrue(screen.textViewInvalidated)
    assertEquals(0, screen.host.framesRequested)
    assertFalse(screen.animates)
  }

  @Test
  fun aFrameOfATextViewAboutToRedrawLeavesTheSlicesToThatDraw() {
    val screen = screen()
    screen.drawHardware()
    val drawnAt = particleTimeOf(screen)
    org.robolectric.shadows.ShadowSystemClock
      .advanceBy(java.time.Duration.ofMillis(16))
    // New text, a reflow: the text view redraws whole this frame.
    screen.textView.invalidate()
    assertTrue(screen.textView.isDirty)
    screen.host.framesRequested = 0

    screen.frame()

    assertEquals(0, screen.host.framesRequested)
    assertEquals(drawnAt, particleTimeOf(screen))
  }

  @Test
  fun aFrameAfterALayoutThatOnlyMovedTheTextViewKeepsAnimating() {
    val screen = screen()
    screen.drawHardware()
    val textView = screen.textView
    // Moved, not resized: the view is dirty but keeps its display list, so nothing draws it unless
    // the frame invalidates it.
    textView.layout(textView.left, textView.top + 40, textView.right, textView.bottom + 40)
    assertTrue(textView.isDirty)
    screen.clearInvalidated()

    screen.frame()

    assertTrue(screen.textViewInvalidated)
  }

  @Test
  fun aFrameWhileTheWindowIsHiddenStopsTheLoop() {
    val screen = screen()
    screen.drawHardware()
    // The activity stopped: its window is no longer visible, while the view stays attached and laid out.
    val attachInfo = ReflectionHelpers.getField<Any>(screen.textView, "mAttachInfo")
    ReflectionHelpers.setField(attachInfo, "mWindowVisibility", View.GONE)
    screen.clearInvalidated()

    screen.frame()

    // It invalidates instead, which a hidden window doesn't draw, and asks for no further frame.
    assertTrue(screen.textViewInvalidated)
    assertFalse(screen.animates)
  }

  @Test
  fun aSoftwareSnapshotKeepsTheNodeTheScreenDraws() {
    val screen = screen()
    screen.drawHardware()
    screen.drawSoftware()

    assertTrue(screen.layerHasDisplayList)
  }

  @Test
  fun aHardwareDrawWithoutAnimatedSlicesDropsTheNode() {
    val screen = screen()
    screen.drawHardware()
    screen.drawer.overlayMode = SpoilerOverlayMode.SOLID
    screen.drawHardware()

    assertFalse(screen.layerHasDisplayList)
  }

  // A text view shorter than its text scrolls it internally: the slices sit in the text's space,
  // below the view's height, and the node must not clip them away.
  @Test
  fun aSliceScrolledIntoAShortTextViewIsNotClippedByTheNode() {
    val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    val style = styleConfig(elements = mapOf("spoiler" to mapOf("color" to 0xFF884422.toInt())))
    val rendered: Spannable =
      render(style, paragraph(text("plain " + "word ".repeat(1500)), spoiler(text("secret")), text(" words")))
    val textView = TextView(activity)
    textView.setTextSize(TypedValue.COMPLEX_UNIT_PX, style.paragraphStyle.fontSize)
    textView.text = rendered
    val host = FrameCountingLayout(activity)
    host.addView(textView, FrameLayout.LayoutParams(WIDTH, 200))
    activity.setContentView(host)
    host.measure(
      View.MeasureSpec.makeMeasureSpec(WIDTH, View.MeasureSpec.EXACTLY),
      View.MeasureSpec.makeMeasureSpec(SCREEN, View.MeasureSpec.EXACTLY),
    )
    host.layout(0, 0, WIDTH, SCREEN)
    val drawer = requireNotNull(SpoilerOverlayDrawer.setupIfNeeded(textView, rendered, null, SpoilerOverlayMode.PARTICLES))
    val layout = requireNotNull(textView.layout)
    val spoilerTop = layout.getLineTop(layout.getLineForOffset(rendered.indexOf("secret")))
    assertTrue(spoilerTop > textView.height)
    textView.scrollTo(0, spoilerTop - 50)
    val screen = Screen(ScrollView(activity), host, textView, rendered, drawer)

    screen.drawHardware()

    assertEquals(1, screen.layeredSliceCount)
    val rect = ReflectionHelpers.getField<List<Any>>(drawer, "layeredRects").first()
    assertTrue(ReflectionHelpers.callInstanceMethod<Float>(rect, "getTop") > textView.height)
    val node = ReflectionHelpers.getField<RenderNode>(ReflectionHelpers.getField<Any>(drawer, "animatedLayer"), "node")
    assertFalse(node.clipToBounds)
    assertTrue(screen.animates)
  }
}
