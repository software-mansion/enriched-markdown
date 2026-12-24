package com.swmansion.enriched.markdown.input

import android.content.ClipboardManager
import android.content.Context
import android.graphics.Bitmap
import android.view.View.MeasureSpec
import android.view.ViewGroup
import com.facebook.react.common.ReactConstants
import com.swmansion.enriched.markdown.input.detection.WordsUtils
import com.swmansion.enriched.markdown.input.editing.ZWSP
import com.swmansion.enriched.markdown.input.events.OnChangeMarkdownEvent
import com.swmansion.enriched.markdown.input.events.OnChangeSelectionEvent
import com.swmansion.enriched.markdown.input.events.OnChangeTextEvent
import com.swmansion.enriched.markdown.input.formatting.BlockStore
import com.swmansion.enriched.markdown.input.formatting.FormattingStore
import com.swmansion.enriched.markdown.input.formatting.InputParser
import com.swmansion.enriched.markdown.input.formatting.MarkdownSerializer
import com.swmansion.enriched.markdown.input.model.IMAGE_PLACEHOLDER
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.InputHeadingStyle
import com.swmansion.enriched.markdown.input.model.StyleType
import com.swmansion.enriched.markdown.input.spans.InputImageLoader
import com.swmansion.enriched.markdown.input.spans.InputImageSpan
import com.swmansion.enriched.markdown.test.EventRecordingContext
import com.swmansion.enriched.markdown.utils.text.ImageDownloader
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.io.File
import java.util.concurrent.Executor

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class ImageInputTest {
  private val context: Context get() = RuntimeEnvironment.getApplication()
  private val events = mutableListOf<String>()
  private val imageRequests = mutableListOf<Pair<String, (Bitmap?) -> Unit>>()
  private val defaultRemoteLoader = ImageDownloader.remoteLoader
  private val defaultLocalImageExecutor = InputImageLoader.localImageExecutor
  private lateinit var view: EnrichedMarkdownTextInputView

  @Before
  fun setUp() {
    ImageDownloader.remoteLoader = { _, url, _, onLoaded -> imageRequests.add(url to onLoaded) }
    InputImageLoader.localImageExecutor = Executor { }
    view = EnrichedMarkdownTextInputView(EventRecordingContext.create(context, events))
    view.id = 1
    view.emitMarkdown = true
    view.setMarkdownStyleFromProps(style())
    view.afterUpdateTransaction()
  }

  @After
  fun tearDown() {
    ImageDownloader.remoteLoader = defaultRemoteLoader
    InputImageLoader.localImageExecutor = defaultLocalImageExecutor
  }

  private fun type(text: String) {
    for (char in text) {
      view.text!!.insert(view.selectionStart, char.toString())
    }
  }

  private fun markdown(): String =
    MarkdownSerializer.serialize(
      view.text.toString(),
      view.allFormattingRangesForSerialization(),
      view.blockStore.allRanges,
    )

  private fun images() = view.formattingStore.allRanges.filter { it.type == StyleType.IMAGE }

  private fun imageBounds() = images().map { it.start to it.end }

  private fun imageSpans(): List<InputImageSpan> {
    val text = view.text!!
    return text.getSpans(0, text.length, InputImageSpan::class.java).sortedBy { text.getSpanStart(it) }
  }

  private fun layOut() {
    view.layoutParams = ViewGroup.LayoutParams(VIEW_WIDTH, ViewGroup.LayoutParams.WRAP_CONTENT)
    view.measure(
      MeasureSpec.makeMeasureSpec(VIEW_WIDTH, MeasureSpec.EXACTLY),
      MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED),
    )
    view.layout(0, 0, VIEW_WIDTH, view.measuredHeight)
  }

  private fun clipboardPlainText(): String {
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    val item = clipboard.primaryClip!!.getItemAt(0)
    return item.text.toString()
  }

  private fun fixtureCases(): List<Pair<String, String>> {
    val fixture = File(System.getProperty("enriched.markdown.input.fixtures"), "images.json")
    val cases = JSONObject(fixture.readText()).getJSONArray("cases")
    return (0 until cases.length()).map { index ->
      when (val case = cases.get(index)) {
        is JSONArray -> case.getString(0) to case.getString(1)
        else -> (case as String) to case
      }
    }
  }

  private fun roundTripThroughTheStores(markdown: String): String {
    val parsed = InputParser.parseToPlainTextAndRanges(markdown)
    val formattingStore = FormattingStore().apply { setRanges(parsed.formattingRanges) }
    val blockStore = BlockStore().apply { setRanges(parsed.blockRanges) }
    return MarkdownSerializer.serialize(parsed.plainText, formattingStore.allRanges, blockStore.allRanges)
  }

  private fun roundTripThroughTheView(markdown: String): String {
    view.setValueFromJS(markdown)
    return markdown()
  }

  @Test
  fun roundTripsTheImageFixturesThroughTheStores() {
    val cases = fixtureCases()
    assertTrue(cases.isNotEmpty())
    for ((markdown, expected) in cases) {
      assertEquals(markdown, expected, roundTripThroughTheStores(markdown))
      assertEquals(markdown, expected, roundTripThroughTheStores(expected))
    }
  }

  @Test
  fun roundTripsTheImageFixturesThroughTheView() {
    for ((markdown, expected) in fixtureCases()) {
      assertEquals(markdown, expected, roundTripThroughTheView(markdown))
      assertEquals(markdown, expected, roundTripThroughTheView(expected))
    }
  }

  @Test
  fun carriesTheUrlAndAltOfAnImageAcrossTheBoundary() {
    val parsed = InputParser.parseToPlainTextAndRanges("x ![日本 😀](https://x.dev/i.png)")
    val image = parsed.formattingRanges.single()

    assertEquals("x $IMAGE", parsed.plainText)
    assertEquals(Triple(StyleType.IMAGE, 2, 3), Triple(image.type, image.start, image.end))
    assertEquals("https://x.dev/i.png", image.url)
    assertEquals("日本 😀", image.alt)
  }

  @Test
  fun insertsAnImageOverTheSelectionAndPutsTheCaretAfterIt() {
    view.setValueFromJS("a b c")
    view.setSelection(2, 3)
    events.clear()

    view.insertImageAtCursor(REMOTE_URL, "alt")

    assertEquals("a $IMAGE c", view.text.toString())
    assertEquals(3 to 3, view.selectionStart to view.selectionEnd)
    assertEquals(listOf(2 to 3), imageBounds())
    assertEquals("a ![alt]($REMOTE_URL) c", markdown())
    assertEquals(1, events.count { it == OnChangeTextEvent.EVENT_NAME })
    assertEquals(1, events.count { it == OnChangeMarkdownEvent.EVENT_NAME })
    assertEquals(1, events.count { it == OnChangeSelectionEvent.EVENT_NAME })
  }

  @Test
  fun insertsAnImageIntoAnEmptyInput() {
    view.insertImageAtCursor("u", "")

    assertEquals("$IMAGE", view.text.toString())
    assertEquals(1, view.selectionStart)
    assertEquals("![](u)", markdown())
  }

  @Test
  fun dropsTheAnchorOfAnEmptyListItemThatGetsAnImage() {
    view.toggleUnorderedList()
    assertEquals("$ZWSP", view.text.toString())

    view.insertImageAtCursor("u", "a")

    assertEquals("$IMAGE", view.text.toString())
    assertEquals(1, view.selectionStart)
    assertEquals("- ![a](u)", markdown())
  }

  @Test
  fun keepsAnImageBelowAnEmptyListItemThatExitsItsList() {
    view.toggleUnorderedList()
    type("a\n\n")
    view.insertImageAtCursor("u", "cat")

    view.setSelection(1)
    type("\n\n")

    assertEquals("a\n\n$IMAGE", view.text.toString())
    assertEquals(1, imageSpans().size)
    assertEquals("- a\n\n\n![cat](u)", markdown())
  }

  @Test
  fun insertsTheSameImageTwiceAsTwoImages() {
    view.insertImageAtCursor("u", "a")
    view.insertImageAtCursor("u", "a")

    assertEquals(listOf(0 to 1, 1 to 2), imageBounds())
    assertEquals("![a](u)![a](u)", markdown())
  }

  @Test
  fun removesAnImageWhenItsCharacterIsDeleted() {
    view.setValueFromJS("a ![alt](u) c")
    view.setSelection(3)

    view.text!!.delete(2, 3)

    assertEquals("a  c", view.text.toString())
    assertEquals(emptyList<Pair<Int, Int>>(), imageBounds())
    assertEquals(emptyList<InputImageSpan>(), imageSpans())
    assertEquals("a  c", markdown())
  }

  @Test
  fun keepsTypedTextNextToAnImageOutOfIt() {
    view.setValueFromJS("![alt](u)")

    view.setSelection(0)
    type("ab")
    view.setSelection(view.text!!.length)
    type("cd")

    assertEquals("ab${IMAGE}cd", view.text.toString())
    assertEquals(listOf(2 to 3), imageBounds())
    assertEquals("ab![alt](u)cd", markdown())
  }

  @Test
  fun keepsAStyleOverAnImageWhileTypingInsideTheStyle() {
    view.setValueFromJS("**a![alt](u)b**")

    view.setSelection(2)
    type("x")

    assertEquals(listOf(1 to 2), imageBounds())
    assertEquals("**a![alt](u)xb**", markdown())
  }

  @Test
  fun replacesASelectedImageWithTypedText() {
    view.setValueFromJS("a![alt](u)b")
    view.setSelection(1, 2)

    view.text!!.replace(1, 2, "x")

    assertEquals(emptyList<Pair<Int, Int>>(), imageBounds())
    assertEquals("axb", markdown())
  }

  @Test
  fun keepsThePlaceholderInTheTextAndInSelectionOffsets() {
    view.setValueFromJS("a ![alt](u) c")

    assertEquals("a $IMAGE c", view.text.toString())
    assertEquals(5, view.selectionStart)
  }

  @Test
  fun copiesImagesAsMarkdownWithTheirAltAsPlainTextAndPastesThemBack() {
    val copied = "a ![alt]($REMOTE_URL) b"
    view.setValueFromJS(copied)
    view.setSelection(0, view.text!!.length)

    assertTrue(view.onTextContextMenuItem(android.R.id.copy))

    assertEquals("a alt b", clipboardPlainText())
    assertEquals(copied, MarkdownClipboard.markdownFromClipboard(context))

    view.setSelection(view.text!!.length)
    assertTrue(view.onTextContextMenuItem(android.R.id.paste))

    assertEquals("a $IMAGE ba $IMAGE b", view.text.toString())
    assertEquals(listOf(2 to 3, 7 to 8), imageBounds())
    assertEquals(listOf("alt", "alt"), images().map { it.alt })
    assertEquals("a ![alt]($REMOTE_URL) ba ![alt]($REMOTE_URL) b", markdown())
  }

  @Test
  fun copiesTheWholeInputWithAltTextAsItsPlainText() {
    view.setValueFromJS("![one](u) and ![](v)")

    view.copyToClipboard()

    assertEquals("one and ", clipboardPlainText())
    assertEquals("![one](u) and ![](v)", MarkdownClipboard.markdownFromClipboard(context))
  }

  @Test
  fun sizesTheImageBoxBeforeTheImageLoads() {
    view.setValueFromJS("a ![alt]($REMOTE_URL) b")

    val span = imageSpans().single()

    assertEquals(2 to 3, view.text!!.getSpanStart(span) to view.text!!.getSpanEnd(span))
    assertEquals(IMAGE_SIZE, span.getSize(view.paint, view.text, 2, 3, null))
    assertNull(span.image!!.bitmap)
    assertEquals(listOf(REMOTE_URL), imageRequests.map { it.first })
  }

  @Test
  fun fitsALoadedImageIntoItsBoxWithoutChangingTheLayout() {
    view.setValueFromJS("a ![alt]($REMOTE_URL) b")
    layOut()
    val span = imageSpans().single()
    val heightBeforeLoading = view.layout.height

    imageRequests.single().second(Bitmap.createBitmap(200, 100, Bitmap.Config.ARGB_8888))
    layOut()

    val bitmap = span.image!!.bitmap!!
    assertEquals(IMAGE_SIZE to IMAGE_SIZE / 2, bitmap.width to bitmap.height)
    assertEquals(IMAGE_SIZE, span.getSize(view.paint, view.text, 2, 3, null))
    assertEquals(heightBeforeLoading, view.layout.height)
    assertSame(span, imageSpans().single())
  }

  @Test
  fun keepsTheBoxSizeAfterAFailedLoad() {
    view.setValueFromJS("a ![alt]($REMOTE_URL) b")
    layOut()
    val span = imageSpans().single()
    val heightBeforeLoading = view.layout.height

    imageRequests.single().second(null)
    layOut()

    assertTrue(span.image!!.hasFailed)
    assertEquals(IMAGE_SIZE, span.getSize(view.paint, view.text, 2, 3, null))
    assertEquals(heightBeforeLoading, view.layout.height)
  }

  @Test
  fun keepsTheLoadedImageWhenFormattingIsAppliedAgain() {
    view.setValueFromJS("a ![alt]($REMOTE_URL) b")
    val span = imageSpans().single()
    imageRequests.single().second(Bitmap.createBitmap(10, 10, Bitmap.Config.ARGB_8888))

    type("c")
    view.applyFormatting()
    view.toggleInlineStyle(StyleType.BOLD)

    assertSame(span, imageSpans().single())
    assertEquals(1, imageRequests.size)
  }

  @Test
  fun reusesALoadedImageForTheSameUrl() {
    view.setValueFromJS("![alt]($REMOTE_URL)")
    imageRequests.single().second(Bitmap.createBitmap(10, 10, Bitmap.Config.ARGB_8888))
    val loaded = imageSpans().single().image

    view.insertImageAtCursor(REMOTE_URL, "again")
    view.setValueFromJS("b ![alt]($REMOTE_URL)")

    assertSame(loaded, imageSpans().single().image)
    assertEquals(1, imageRequests.size)
  }

  @Test
  fun requestsAFailedImageAgainWhenAnImageIsInserted() {
    view.setValueFromJS("![alt]($REMOTE_URL)")
    imageRequests.single().second(null)
    val failed = imageSpans().single().image!!

    view.insertImageAtCursor(REMOTE_URL, "again")
    imageRequests.last().second(Bitmap.createBitmap(10, 10, Bitmap.Config.ARGB_8888))

    assertEquals(2, imageRequests.size)
    assertEquals(false, failed.hasFailed)
    assertEquals(listOf(failed, failed), imageSpans().map { it.image })
  }

  @Test
  fun resizesTheImageBoxWhenTheStyleChanges() {
    view.setValueFromJS("![alt](u)")

    view.setMarkdownStyleFromProps(style(inlineImageSize = 2f * IMAGE_SIZE))
    view.afterUpdateTransaction()

    assertEquals(2 * IMAGE_SIZE, imageSpans().single().getSize(view.paint, view.text, 0, 1, null))
  }

  @Test
  fun endsAWordAtAnImage() {
    assertEquals(1, WordsUtils.tokenStart("$IMAGE@jo", 4))
    assertEquals(listOf("ab", "cd"), WordsUtils.getAffectedWords("ab${IMAGE}cd", 0, 5).map { it.word })
  }

  private fun style(inlineImageSize: Float = IMAGE_SIZE.toFloat()) =
    InputFormatterStyle(
      boldColor = null,
      italicColor = null,
      linkColor = 0,
      linkUnderline = true,
      linkBackgroundColor = 0,
      linkVariants = emptyList(),
      spoilerColor = 0,
      spoilerBackgroundColor = 0,
      headings = List(6) { InputHeadingStyle(null, ReactConstants.UNSET, null) },
      inlineImageSize = inlineImageSize,
    )

  companion object {
    private const val IMAGE = IMAGE_PLACEHOLDER
    private const val IMAGE_SIZE = 24
    private const val VIEW_WIDTH = 400
    private const val REMOTE_URL = "https://x.dev/i.png"
  }
}
