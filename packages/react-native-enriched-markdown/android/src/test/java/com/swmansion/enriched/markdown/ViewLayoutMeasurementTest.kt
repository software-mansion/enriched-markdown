package com.swmansion.enriched.markdown

import android.app.Activity
import android.os.Looper
import android.text.SpannableStringBuilder
import android.view.View
import android.view.ViewGroup
import com.facebook.react.uimanager.DisplayMetricsHolder
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.parser.Parser
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.annotation.LooperMode
import org.robolectric.util.ReflectionHelpers

// A view whose text changed stores the size of the new text from the layout it built to draw it,
// instead of laying the whole text out again for the measurement: the size must be the one the
// measurement would store.
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@LooperMode(LooperMode.Mode.PAUSED)
class ViewLayoutMeasurementTest {
  private companion object {
    const val WIDTH = 600
    const val VIEW_ID = 7301
    const val REFERENCE_ID = 7302
  }

  private val sentence = "A paragraph of markdown that wraps over several lines of the view when it is laid out."

  @Before
  fun initDisplayMetrics() {
    DisplayMetricsHolder.initDisplayMetricsIfNotInitialized(RuntimeEnvironment.getApplication())
  }

  @After
  fun release() {
    MeasurementStore.release(VIEW_ID)
    MeasurementStore.release(REFERENCE_ID)
  }

  private fun markdownOf(
    paragraphs: Int,
    prefix: String = "",
  ): Pair<String, MarkdownASTNode> {
    val texts = (1..paragraphs).map { "$prefix$it. $sentence" }
    val document = MarkdownASTNode(MarkdownASTNode.NodeType.Document, children = texts.map { paragraph(text(it)) })
    return texts.joinToString("\n\n") to document
  }

  // As a measurement at the view's width leaves the store before the view renders.
  private fun measuredAt(
    id: Int,
    width: Int = WIDTH,
  ) {
    MeasurementStore.store(id, "", android.text.TextPaint())
    MeasurementStore.data.computeIfPresent(id) { _, entry -> entry.copy(cachedWidth = width.toFloat()) }
  }

  private fun newView(activity: Activity): EnrichedMarkdownText {
    val view = EnrichedMarkdownText(activity)
    view.id = VIEW_ID
    view.setMarkdownStyle(MarkdownRenderTestSupport.exportStyleMap())
    return view
  }

  private fun show(
    view: EnrichedMarkdownText,
    paragraphs: Int,
    prefix: String = "",
  ): String {
    val (markdown, ast) = markdownOf(paragraphs, prefix)
    Parser.shared.remember(markdown, ast)
    view.setMarkdownContent(markdown)
    view.commitProps()
    val deadline = System.currentTimeMillis() + 5000
    while (view.renderedMarkdown != markdown) {
      shadowOf(Looper.getMainLooper()).idle()
      assertTrue("never rendered $markdown", System.currentTimeMillis() < deadline)
      Thread.sleep(5)
    }
    shadowOf(Looper.getMainLooper()).idle()
    return markdown
  }

  // Fabric's frame: measured exactly at its size, then laid out.
  private fun frame(
    view: View,
    width: Int,
    height: Int = 2000,
  ) {
    view.measure(
      View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
      View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY),
    )
    view.layout(0, 0, width, height)
  }

  // What the measurement stores for the view's text, laid out in full.
  private fun referenceSize(view: EnrichedMarkdownText): Long {
    measuredAt(REFERENCE_ID)
    MeasurementStore.store(REFERENCE_ID, SpannableStringBuilder(view.text), view.paint, view.trailingMarginBottomPx())
    return MeasurementStore.data.getValue(REFERENCE_ID).cachedSize
  }

  private fun storedSize(): Long = MeasurementStore.data.getValue(VIEW_ID).cachedSize

  private fun waitsForLayout(view: EnrichedMarkdownText): Boolean = ReflectionHelpers.getField(view.layoutManager, "checkWhenLaidOut")

  // Only a size stored from the view's layout records its lines; measuring the text clears them.
  private fun storedFromViewLayout(): Boolean =
    ReflectionHelpers.getField<Map<Int, Any>>(MeasurementStore, "laidOutLines").containsKey(VIEW_ID)

  // Lays nothing out, as React Native's views leave their children to Fabric, which frames each.
  private class FabricHost(
    context: android.content.Context,
  ) : ViewGroup(context) {
    override fun onLayout(
      changed: Boolean,
      l: Int,
      t: Int,
      r: Int,
      b: Int,
    ) = Unit
  }

  private fun host(activity: Activity): ViewGroup =
    FabricHost(activity).also { activity.setContentView(it, ViewGroup.LayoutParams(WIDTH, ViewGroup.LayoutParams.WRAP_CONTENT)) }

  @Test
  fun aViewGivenItsTextBeforeItsFrameStoresTheSizeWhenItIsLaidOut() {
    val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    measuredAt(VIEW_ID)
    val view = newView(activity)
    host(activity).addView(view)
    show(view, paragraphs = 8)

    // No frame yet: nothing laid out, nothing measured.
    assertTrue(waitsForLayout(view))

    frame(view, WIDTH)

    assertFalse(waitsForLayout(view))
    assertTrue(storedFromViewLayout())
    assertEquals(referenceSize(view), storedSize())
    // Kept for measuring at other widths with the paint the view lays its text out with.
    assertEquals(
      view.paint.textSize,
      MeasurementStore.data
        .getValue(VIEW_ID)
        .paintParams.fontSize,
    )
    view.cleanup()
  }

  // Text extending what the view shows is patched into its buffer, and its layout reflows.
  @Test
  fun aViewWithAFrameStoresTheSizeOfExtendedTextFromItsLayout() {
    val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    measuredAt(VIEW_ID)
    val view = newView(activity)
    host(activity).addView(view)
    show(view, paragraphs = 3)
    frame(view, WIDTH)

    show(view, paragraphs = 9)

    assertFalse(waitsForLayout(view))
    assertTrue(storedFromViewLayout())
    assertEquals(referenceSize(view), storedSize())
    view.cleanup()
  }

  // New text replaces the view's buffer: TextView drops its layout and asks for a layout pass, which
  // runs now instead of before the next draw.
  @Test
  fun aViewWithAFrameStoresTheSizeOfOtherTextFromTheLayoutItBuildsForIt() {
    val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    measuredAt(VIEW_ID)
    val view = newView(activity)
    host(activity).addView(view)
    show(view, paragraphs = 3)
    frame(view, WIDTH)
    val layoutBefore = view.layout

    show(view, paragraphs = 9, prefix = "Other ")

    assertTrue(view.layout != null && view.layout !== layoutBefore)
    assertFalse(view.isLayoutRequested)
    assertFalse(waitsForLayout(view))
    assertTrue(storedFromViewLayout())
    assertEquals(referenceSize(view), storedSize())
    view.cleanup()
  }

  // Fabric frames a view before its first render lands.
  @Test
  fun aViewFramedBeforeItsFirstTextStoresTheSizeFromItsLayout() {
    val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    measuredAt(VIEW_ID)
    val view = newView(activity)
    host(activity).addView(view)
    frame(view, WIDTH)

    show(view, paragraphs = 5)

    assertTrue(storedFromViewLayout())
    assertEquals(referenceSize(view), storedSize())
    view.cleanup()
  }

  @Test
  fun textChangingWhileTheCheckWaitsIsCheckedAsItIsWhenLaidOut() {
    val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    measuredAt(VIEW_ID)
    val view = newView(activity)
    host(activity).addView(view)
    show(view, paragraphs = 2)
    show(view, paragraphs = 7)
    assertTrue(waitsForLayout(view))

    frame(view, WIDTH)

    assertTrue(storedFromViewLayout())
    assertEquals(referenceSize(view), storedSize())
    view.cleanup()
  }

  // A TextView that hyphenates (the default below Android 10) breaks lines where the measurement
  // doesn't: its text is measured in full, at once, as before.
  @Test
  fun aViewThatHyphenatesIsMeasuredInFullAtOnce() {
    val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    measuredAt(VIEW_ID)
    val view = newView(activity)
    view.hyphenationFrequency = android.text.Layout.HYPHENATION_FREQUENCY_NORMAL
    host(activity).addView(view)
    show(view, paragraphs = 6)

    assertFalse(waitsForLayout(view))
    frame(view, WIDTH)
    assertFalse(storedFromViewLayout())
    view.cleanup()
  }

  // Laid out narrower than measured (a flex row's basis), the view's layout is not the
  // measurement's: the text is measured in full at the measured width.
  @Test
  fun aViewLaidOutAtAnotherWidthIsMeasuredInFull() {
    val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    measuredAt(VIEW_ID)
    val view = newView(activity)
    host(activity).addView(view)
    show(view, paragraphs = 6)

    frame(view, WIDTH / 2)

    assertFalse(waitsForLayout(view))
    assertFalse(storedFromViewLayout())
    assertEquals(referenceSize(view), storedSize())
    view.cleanup()
  }
}
