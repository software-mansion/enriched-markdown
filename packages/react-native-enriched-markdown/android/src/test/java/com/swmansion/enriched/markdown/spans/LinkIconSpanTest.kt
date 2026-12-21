package com.swmansion.enriched.markdown.spans

import android.content.pm.ApplicationInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.text.Spannable
import android.text.TextPaint
import com.facebook.react.bridge.JavaOnlyArray
import com.facebook.react.bridge.JavaOnlyMap
import com.facebook.react.modules.i18nmanager.I18nUtil
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.styles.StyleConfig
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.render
import com.swmansion.enriched.markdown.test.MarkdownRenderTestSupport.styleMap
import com.swmansion.enriched.markdown.test.TestAstFactory.highlight
import com.swmansion.enriched.markdown.test.TestAstFactory.link
import com.swmansion.enriched.markdown.test.TestAstFactory.paragraph
import com.swmansion.enriched.markdown.test.TestAstFactory.text
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.math.ceil
import kotlin.math.floor

// The inline icon covers the link's first word, which it draws itself; the rest of the link wraps as text.
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class LinkIconSpanTest {
  @Test
  fun theIconCoversTheFirstWordAndLeavesTheTextAsItIs() {
    val rendered = renderLink(text(" Thread title here"))

    assertEquals("Thread", covered(rendered))
    assertEquals(" Thread title here", rendered.toString())
  }

  @Test
  fun theIconStopsWhereTheStyleChanges() {
    assertEquals("Thr", covered(renderLink(text("Thr"), highlight(text("ead")), text(" title"))))
  }

  @Test
  fun theIconKeepsAWholeEmojiAndOneCjkCharacter() {
    assertEquals("🚀", covered(renderLink(text("🚀 launch day"))))
    assertEquals("中", covered(renderLink(text("中文标题"))))
  }

  // A long unbroken token would otherwise be one unbreakable unit wider than a narrow line.
  @Test
  fun aLongWordIsCoveredOnlyAsFarAsEightFontSizes() {
    val word = "Averyveryveryverylongunbrokenidentifier"
    val rendered = renderLink(text(word))
    val run = covered(rendered)

    assertTrue(run.length in 2 until word.length)
    val paint = TextPaint().apply { textSize = FONT_SIZE }
    assertTrue(paint.measureText(run) <= FONT_SIZE * (8f - LinkIconSpan.ICON_SLOT_RATIO) + 1f)
  }

  // Bidi treats a replacement span as neutral, so the covered word could move in a right-to-left paragraph,
  // which then draws its links without icons. Each paragraph is checked for itself.
  @Test
  fun onlyTheRightToLeftParagraphLosesItsIcon() {
    val rendered =
      render(
        style(),
        paragraph(link(URL, text("First")), text(" and "), link(URL, text("Second"))),
        paragraph(text("שלום "), link(URL, text("Third"))),
      )

    val covered =
      rendered.getSpans(0, rendered.length, LinkIconSpan::class.java).map {
        rendered.subSequence(rendered.getSpanStart(it), rendered.getSpanEnd(it)).toString()
      }
    assertEquals(listOf("First", "Second"), covered.sorted())
  }

  // Without a left-to-right letter outside a replacement, a paragraph takes the layout's direction.
  @Test
  fun aLoneWordKeepsItsIconOnALeftToRightDevice() {
    assertEquals("Docs", covered(render(style(), paragraph(link(URL, text("Docs"))))))
  }

  @Test
  @Config(qualifiers = "ar")
  fun onARightToLeftDeviceALoneWordLosesItsIcon() {
    assertNull(iconSpan(render(style(), paragraph(link(URL, text("Docs"))))))
    assertEquals("Docs", covered(render(style(), paragraph(link(URL, text("Docs")), text(" here")))))
    assertEquals("Docs", covered(render(style(), paragraph(text("See "), link(URL, text("Docs"))))))
  }

  // Each word is covered by its own icon, so neither gives the paragraph its direction.
  @Test
  @Config(qualifiers = "ar")
  fun onARightToLeftDeviceIconLinksDoNotVouchForEachOther() {
    val rendered = render(style(), paragraph(link(URL, text("Docs")), text(" "), link(URL, text("Api"))))

    assertTrue(rendered.getSpans(0, rendered.length, LinkIconSpan::class.java).isEmpty())
  }

  @Test
  fun aForcedRightToLeftLayoutCountsAsRightToLeft() {
    val context = RuntimeEnvironment.getApplication()
    context.applicationInfo.flags = context.applicationInfo.flags or ApplicationInfo.FLAG_SUPPORTS_RTL
    I18nUtil.instance.forceRTL(context, true)
    try {
      assertNull(iconSpan(render(style(), paragraph(link(URL, text("Docs"))))))
    } finally {
      I18nUtil.instance.forceRTL(context, false)
    }
  }

  @Test
  fun theIconTakesItsSlotBeforeTheWord() {
    val rendered = renderLink(text("Thread title"))
    val icon = iconSpan(rendered)!!
    val paint = TextPaint().apply { textSize = FONT_SIZE }
    val width = icon.getSize(paint, rendered, rendered.getSpanStart(icon), rendered.getSpanEnd(icon), null)

    assertEquals(ceil(FONT_SIZE * LinkIconSpan.ICON_SLOT_RATIO + paint.measureText("Thread")).toInt(), width)
    val bitmap = Bitmap.createBitmap(200, 40, Bitmap.Config.ARGB_8888)
    icon.draw(Canvas(bitmap), rendered, rendered.getSpanStart(icon), rendered.getSpanEnd(icon), 0f, 0, 30, 40, paint)
    val metrics = paint.fontMetrics
    val iconCentre = 30 + (metrics.ascent + metrics.descent) / 2
    assertEquals(Color.RED, bitmap.getPixel((FONT_SIZE / 2).toInt(), iconCentre.toInt()))
  }

  @Test
  fun aStreamingEffectFadesTheIconAndItsWordOnce() {
    val rendered = renderLink(text("Thread title")) as Spannable
    val icon = iconSpan(rendered)!!
    val start = rendered.getSpanStart(icon)
    val end = rendered.getSpanEnd(icon)
    rendered.setSpan(
      StreamingEffectSpan(Color.BLACK, tintAmount = 0f, opacity = 0.5f, objectOpacity = 0.25f),
      start,
      end,
      Spannable.SPAN_EXCLUSIVE_EXCLUSIVE,
    )
    var wordAlpha = 0
    val bitmap = Bitmap.createBitmap(200, 40, Bitmap.Config.ARGB_8888)
    val canvas =
      object : Canvas(bitmap) {
        override fun drawText(
          text: CharSequence,
          start: Int,
          end: Int,
          x: Float,
          y: Float,
          paint: Paint,
        ) {
          wordAlpha = paint.alpha
        }
      }
    val paint = TextPaint().apply { textSize = FONT_SIZE }
    icon.draw(canvas, rendered, start, end, 0f, 0, 30, 40, paint)

    val metrics = paint.fontMetrics
    val iconCentre = 30 + (metrics.ascent + metrics.descent) / 2
    assertEquals(127f, wordAlpha.toFloat(), 1f)
    assertEquals(64f, Color.alpha(bitmap.getPixel((FONT_SIZE / 2).toInt(), iconCentre.toInt())).toFloat(), 1f)
  }

  // A replacement span gets no background from its line, so the icon's word draws the variant's own,
  // and none when the variant has none, whatever an earlier run left on the line's paint.
  @Test
  fun theCoveredWordDrawsOnlyTheVariantBackground() {
    assertEquals(Color.RED, cornerAfterDrawing(renderLink(text("Thread title"), backgroundColor = Color.RED)))
    assertEquals(Color.TRANSPARENT, cornerAfterDrawing(renderLink(text("Thread title"))))
  }

  // A replacement span gets the line's baseline, so in a superscript it applies the run's shift itself
  // when drawing. When measuring it must not: the layout adds the shift to the measured line.
  @Test
  fun aSuperscriptIconIsDrawnShiftedAndMeasuredUnshifted() {
    val rendered = renderLink(text("Thread"))
    val icon = iconSpan(rendered)!!
    var baseline = Float.NaN
    val canvas =
      object : Canvas(Bitmap.createBitmap(200, 40, Bitmap.Config.ARGB_8888)) {
        override fun drawText(
          text: CharSequence,
          start: Int,
          end: Int,
          x: Float,
          y: Float,
          paint: Paint,
        ) {
          baseline = y
        }
      }
    val superscript =
      TextPaint().apply {
        textSize = SUPERSCRIPT_SIZE
        baselineShift = -6
      }
    icon.draw(canvas, rendered, rendered.getSpanStart(icon), rendered.getSpanEnd(icon), 0f, 0, 30, 40, superscript)
    assertEquals(24f, baseline)

    // The font-size icon is taller than the superscript text, so it sets the run's height.
    val fm = Paint.FontMetricsInt()
    icon.getSize(superscript, rendered, rendered.getSpanStart(icon), rendered.getSpanEnd(icon), fm)
    val text = superscript.fontMetricsInt
    val iconTop = floor((text.ascent + text.descent - FONT_SIZE) / 2).toInt()
    assertTrue(iconTop < text.ascent)
    assertEquals(iconTop, fm.ascent)
  }

  private fun cornerAfterDrawing(rendered: Spannable): Int {
    val icon = iconSpan(rendered)!!
    val linePaint =
      TextPaint().apply {
        textSize = FONT_SIZE
        bgColor = Color.GREEN
      }
    val bitmap = Bitmap.createBitmap(200, 40, Bitmap.Config.ARGB_8888)
    icon.draw(Canvas(bitmap), rendered, rendered.getSpanStart(icon), rendered.getSpanEnd(icon), 0f, 0, 30, 40, linePaint)
    return bitmap.getPixel(1, 1)
  }

  private fun renderLink(
    vararg children: MarkdownASTNode,
    backgroundColor: Int = Color.TRANSPARENT,
  ): Spannable = render(style(backgroundColor), paragraph(link(URL, *children)))

  private fun covered(rendered: Spannable): String {
    val icon = iconSpan(rendered)!!
    return rendered.subSequence(rendered.getSpanStart(icon), rendered.getSpanEnd(icon)).toString()
  }

  private fun iconSpan(rendered: Spannable): LinkIconSpan? = rendered.getSpans(0, rendered.length, LinkIconSpan::class.java).singleOrNull()

  private fun style(backgroundColor: Int = Color.TRANSPARENT): StyleConfig {
    val map = styleMap()
    map.putMap("link", (map.getMap("link") as JavaOnlyMap).apply { putString("fontFamily", "") })
    map.putArray(
      "linkVariants",
      JavaOnlyArray.of(
        JavaOnlyMap.of(
          "pattern",
          "^app://",
          "color",
          Color.BLUE,
          "underline",
          false,
          "backgroundColor",
          backgroundColor,
          "fontFamily",
          "",
          "inlineIcon",
          JavaOnlyMap.of("iconUri", ICON_URI),
        ),
      ),
    )
    return StyleConfig(map, RuntimeEnvironment.getApplication(), false, 0f)
  }

  private companion object {
    const val URL = "app://thread/1"
    const val FONT_SIZE = 16f
    const val SUPERSCRIPT_SIZE = 10f

    // A 4×4 opaque red PNG, so the icon loads synchronously and reserves its slot.
    const val ICON_URI =
      "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAEklEQVR4nGP4z8DwHxkzkC4AADxAH+HggXe0AAAAAElFTkSuQmCC"
  }
}
