package com.swmansion.enriched.markdown.input

import android.content.Context
import android.view.View
import com.facebook.react.bridge.JavaOnlyMap
import com.facebook.react.uimanager.DisplayMetricsHolder
import com.facebook.yoga.YogaMeasureMode
import com.facebook.yoga.YogaMeasureOutput
import com.swmansion.enriched.markdown.input.layout.InputMeasurementStore
import com.swmansion.enriched.markdown.utils.input.MarkdownStyleParser
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

// Yoga sizes a new input from its props, before the view exists. When that height is not the one
// the view needs, the last lines are cut off or a gap is left below them until the text changes.
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class InputInitialMeasureTest {
  private val context: Context =
    RuntimeEnvironment.getApplication().also { DisplayMetricsHolder.initDisplayMetricsIfNotInitialized(it) }

  private val sentence = "The quick brown fox jumps over the lazy dog while the band plays on in the park"

  private fun markdownStyle(): JavaOnlyMap {
    val style =
      JavaOnlyMap.of(
        "link",
        JavaOnlyMap.of("color", 0, "underline", true, "backgroundColor", 0),
        "spoiler",
        JavaOnlyMap.of("color", 0, "backgroundColor", 0),
      )
    for (level in 1..6) {
      style.putMap("h$level", JavaOnlyMap.of("fontSize", 32.0 - 2 * level, "fontWeight", "bold", "color", 0))
    }
    return style
  }

  private fun initialHeight(
    markdown: String,
    width: Int,
    fontFamily: String,
    fontWeight: String,
  ): Int {
    val props =
      JavaOnlyMap.of(
        "defaultValue",
        markdown,
        "fontSize",
        FONT_SIZE,
        "fontFamily",
        fontFamily,
        "fontWeight",
        fontWeight,
        "markdownStyle",
        markdownStyle(),
      )
    val size = InputMeasurementStore.getMeasureById(context, null, width.toFloat(), 0f, YogaMeasureMode.UNDEFINED, props)
    return YogaMeasureOutput.getHeight(size).toInt()
  }

  private fun drawnHeight(
    markdown: String,
    width: Int,
    fontFamily: String,
    fontWeight: String,
  ): Int {
    val view = EnrichedMarkdownTextInputView(context)
    view.setFontSizeFromProps(FONT_SIZE.toFloat())
    view.setFontFamily(fontFamily.ifEmpty { null })
    view.setFontWeight(fontWeight.ifEmpty { null })
    view.setMarkdownStyleFromProps(MarkdownStyleParser.parse(markdownStyle(), context.assets))
    view.setValueFromJS(markdown)
    view.afterUpdateTransaction()
    view.measure(
      View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
      View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED),
    )
    return view.layout.height
  }

  private fun assertInitialHeightIsTheDrawnOne(
    markdown: String,
    fontFamily: String = "",
    fontWeight: String = "",
  ) {
    val widths = 200..400 step 10
    assertEquals(
      widths.associateWith { drawnHeight(markdown, it, fontFamily, fontWeight) },
      widths.associateWith { initialHeight(markdown, it, fontFamily, fontWeight) },
    )
  }

  @Test
  fun measuresBoldText() = assertInitialHeightIsTheDrawnOne("**$sentence**")

  @Test
  fun measuresItalicText() = assertInitialHeightIsTheDrawnOne("*$sentence*")

  @Test
  fun measuresHeadingsAndInlineStylesTogether() =
    assertInitialHeightIsTheDrawnOne("# Heading\n\n**$sentence**\n\n## Another heading\n\n$sentence, *$sentence*")

  @Test
  fun measuresTheInputsFontFamily() = assertInitialHeightIsTheDrawnOne("# Heading\n\n$sentence, **$sentence**", fontFamily = "monospace")

  @Test
  fun measuresTheInputsFontWeight() = assertInitialHeightIsTheDrawnOne("$sentence, *$sentence*", fontWeight = "bold")

  private companion object {
    const val FONT_SIZE = 16.0
  }
}
