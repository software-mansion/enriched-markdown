package com.swmansion.enriched.markdown.input.formatting

import android.text.Spannable
import android.text.Spanned
import android.text.TextPaint
import android.text.style.CharacterStyle
import com.facebook.react.views.text.TextAttributes
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.FormattingRange
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.StyleType
import com.swmansion.enriched.markdown.input.spans.InputAdmonitionSpan
import com.swmansion.enriched.markdown.input.spans.InputImageLoader
import com.swmansion.enriched.markdown.input.spans.InputListItemSpacingSpan
import com.swmansion.enriched.markdown.input.spans.relayoutFrom
import com.swmansion.enriched.markdown.input.styles.AdmonitionBlockHandler
import com.swmansion.enriched.markdown.input.styles.BlockHandler
import com.swmansion.enriched.markdown.input.styles.BlockquoteBlockHandler
import com.swmansion.enriched.markdown.input.styles.BoldStyleHandler
import com.swmansion.enriched.markdown.input.styles.CodeBlockHandler
import com.swmansion.enriched.markdown.input.styles.HeadingBlockHandler
import com.swmansion.enriched.markdown.input.styles.ImageStyleHandler
import com.swmansion.enriched.markdown.input.styles.ItalicStyleHandler
import com.swmansion.enriched.markdown.input.styles.LinkStyleHandler
import com.swmansion.enriched.markdown.input.styles.OrderedListBlockHandler
import com.swmansion.enriched.markdown.input.styles.SpoilerStyleHandler
import com.swmansion.enriched.markdown.input.styles.StrikethroughStyleHandler
import com.swmansion.enriched.markdown.input.styles.StyleHandler
import com.swmansion.enriched.markdown.input.styles.TableBlockHandler
import com.swmansion.enriched.markdown.input.styles.TaskListBlockHandler
import com.swmansion.enriched.markdown.input.styles.UnderlineStyleHandler
import com.swmansion.enriched.markdown.input.styles.UnorderedListBlockHandler
import com.swmansion.enriched.markdown.utils.common.CodeBlockHighlighter

/**
 * Marker interface so we only remove spans we created, leaving
 * system spans (IME underline, selection highlight) untouched.
 */
interface MarkdownSpan {
  val identity: Any? get() = null
}

/**
 * @property displayDensity px-per-dp of the host display, handed to the list block
 *   handlers so they can build density-correct spans without a Context. This is a
 *   platform constant, not style data, which is why it lives here rather than in
 *   [InputFormatterStyle].
 */
class InputFormatter(
  private val displayDensity: Float = 1f,
  imageLoader: InputImageLoader? = null,
  private val highlightCode: CodeHighlighter = CodeBlockHighlighter::tokens,
) {
  val handlers: Map<StyleType, StyleHandler> =
    mapOf(
      StyleType.BOLD to BoldStyleHandler(),
      StyleType.ITALIC to ItalicStyleHandler(),
      StyleType.UNDERLINE to UnderlineStyleHandler(),
      StyleType.STRIKETHROUGH to StrikethroughStyleHandler(),
      StyleType.LINK to LinkStyleHandler(),
      StyleType.SPOILER to SpoilerStyleHandler(),
      StyleType.IMAGE to ImageStyleHandler(displayDensity, imageLoader),
    )

  private val tableHandler = TableBlockHandler(displayDensity)
  private val codeTokenStamper = CodeTokenStamper(highlightCode)

  /**
   * Block handlers, keyed by block type. A single [HeadingBlockHandler] serves all
   * six heading levels — it reads the level from the [BlockRange] — so it is mapped
   * under every `HEADING_n` key. One [UnorderedListBlockHandler] serves every list
   * depth (depth lives on the range), so it is mapped under the single list key.
   */
  val blockHandlers: Map<BlockType, BlockHandler> =
    buildMap {
      val heading = HeadingBlockHandler()
      for (type in BlockType.HEADINGS) put(type, heading)
      put(BlockType.UNORDERED_LIST_ITEM, UnorderedListBlockHandler(displayDensity))
      put(BlockType.ORDERED_LIST_ITEM, OrderedListBlockHandler(displayDensity))
      put(BlockType.BLOCKQUOTE, BlockquoteBlockHandler(displayDensity))
      put(BlockType.CODE_BLOCK, CodeBlockHandler(displayDensity))
      put(BlockType.TASK_LIST_ITEM, TaskListBlockHandler(displayDensity))
      put(BlockType.TABLE_ROW, tableHandler)
      put(BlockType.ADMONITION, AdmonitionBlockHandler(displayDensity))
    }

  fun handlerForBlock(type: BlockType): BlockHandler? = blockHandlers[type]

  private var style: InputFormatterStyle? = null

  /** Body TextInput fontSize/lineHeight (SP) for derived heading line heights. */
  var bodyTextAttributes: TextAttributes = TextAttributes()

  var textPaint: TextPaint? = null
  var contentWidth: Int = 0

  private var isMeasuring = false

  fun updateStyle(newStyle: InputFormatterStyle): Boolean {
    if (newStyle == style) return false
    style = newStyle
    return true
  }

  fun resolveHeadingFontSizePx(level: Int): Float? = style?.headingStyle(level)?.fontSizePx

  fun applyFormatting(
    spannable: Spannable,
    ranges: List<FormattingRange>,
  ) {
    val currentStyle = style ?: return

    val blockSpanClasses = blockHandlers.values.flatMap { it.spanClasses() }.toSet()
    val existingSpans =
      spannable
        .getSpans(0, spannable.length, MarkdownSpan::class.java)
        .filterIsInstance<CharacterStyle>()
        .filter { span -> blockSpanClasses.none { it.isInstance(span) } }
    val linkSpanClasses = handlers[StyleType.LINK]?.spanClasses().orEmpty().toSet()
    val existingLinkSpans = existingSpans.filter { span -> linkSpanClasses.any { it.isInstance(span) } }
    for (span in existingLinkSpans) {
      spannable.removeSpan(span)
    }

    val desired = mutableListOf<Pair<SpanDescriptor, CharacterStyle>>()
    for (range in ranges) {
      if (range.start >= range.end || range.start < 0 || range.end > spannable.length) continue
      if (range.type == StyleType.IMAGE && !range.coversOnePlaceholder(spannable)) continue
      val handler = handlers[range.type] ?: continue
      for (span in handler.createSpans(range, currentStyle)) {
        desired.add(descriptor(span, range.start, range.end) to span)
      }
    }

    val existing =
      existingSpans
        .filter { span -> span !in existingLinkSpans }
        .map { span -> descriptor(span, spannable.getSpanStart(span), spannable.getSpanEnd(span)) to span }

    val desiredSet = desired.map { it.first }.toSet()
    val existingSet = existing.map { it.first }.toSet()

    if (desiredSet == existingSet) return

    for ((desc, span) in existing) {
      if (desc !in desiredSet) {
        spannable.removeSpan(span)
      }
    }

    for ((desc, span) in desired) {
      if (desc !in existingSet) {
        spannable.setSpan(span, desc.start, desc.end, Spannable.SPAN_EXCLUSIVE_EXCLUSIVE)
      }
    }
  }

  /**
   * Applies each block range's paragraph-scoped spans via its handler, after the
   * inline pass. Mirrors [applyFormatting]: removes the block spans we previously
   * set (identified by the registered handlers' [BlockHandler.spanClasses]) and
   * re-applies from the current ranges. With no handlers registered (PR1) both
   * the cleanup and the apply loops are no-ops, so block formatting is inert.
   */
  fun applyBlockFormatting(
    spannable: Spannable,
    blockRanges: List<BlockRange>,
  ) = applyBlockFormatting(spannable, blockRanges, 0, spannable.length)

  /**
   * Re-stamps block spans, scoped to `[scopeStart, scopeEnd)`. Only the block spans
   * we created that intersect the scope are removed, and only the block ranges
   * intersecting the scope are re-applied — so an edit re-normalizes just the
   * affected line(s) instead of the whole document on every keystroke. Pass the
   * full document range for a wholesale re-apply (import / style change).
   */
  fun applyBlockFormatting(
    spannable: Spannable,
    blockRanges: List<BlockRange>,
    scopeStart: Int,
    scopeEnd: Int,
  ) {
    val currentStyle = style ?: return
    if (blockHandlers.isEmpty()) return

    val start = scopeStart.coerceIn(0, spannable.length)
    val end = scopeEnd.coerceIn(start, spannable.length)

    val blockSpanClasses =
      blockHandlers.values
        .filter { it !== tableHandler }
        .flatMap { it.spanClasses() }
        .toSet()

    val spansInScope = spannable.getSpans(start, end, MarkdownSpan::class.java)
    val existingBlockSpans =
      spansInScope
        .filter { span -> blockSpanClasses.any { it.isInstance(span) } }
        .filter { span -> spannable.getSpanEnd(span) > start || spannable.getSpanStart(span) >= start }
    val headerStarts = existingBlockSpans.mapNotNullTo(mutableSetOf()) { span -> headerStart(spannable, span) }
    for (span in existingBlockSpans) {
      spannable.removeSpan(span)
    }

    val tableSpanClasses = tableHandler.spanClasses()
    val hasTables =
      blockRanges.any { it.type == BlockType.TABLE_ROW } || spansInScope.any { span -> tableSpanClasses.any { it.isInstance(span) } }
    if (hasTables) {
      tableHandler.stampTables(spannable, blockRanges, start, end, currentStyle, textPaint ?: TextPaint(), contentWidth) { row ->
        !isMeasuring && row.start <= end && row.end >= start
      }
    }

    for ((index, range) in blockRanges.withIndex()) {
      val isAnchor = range.length == 0 && range.type in BlockType.ANCHORED
      if (!isAnchor && (range.start >= range.end || range.start < 0 || range.end > spannable.length)) continue
      if (isAnchor && (range.start < 0 || range.start > spannable.length)) continue
      if (isAnchor) {
        if (range.start < start || range.start > end) continue
      } else if (range.end <= start || range.start >= end) {
        continue
      }
      val handler = blockHandlers[range.type] ?: continue

      // Extend a zero-length anchor to cover the next character (usually '\n') so
      // the Layout gives the empty line the block's metrics. At the very end of
      // text the span stays zero-length; the view-level paint override handles
      // cursor height for that edge case.
      val coversLineBreak = isAnchor && range.start < spannable.length
      val anchorEnd = if (coversLineBreak) range.start + 1 else range.end
      val growth =
        when {
          coversLineBreak -> Spannable.SPAN_INCLUSIVE_EXCLUSIVE
          isAnchor -> Spannable.SPAN_INCLUSIVE_INCLUSIVE
          else -> Spannable.SPAN_EXCLUSIVE_EXCLUSIVE
        }
      val flags = growth or (handler.spanPriority shl Spanned.SPAN_PRIORITY_SHIFT)
      val startsRun = blockRanges.getOrNull(index - 1)?.let { continuesRun(it, range) } != true
      val endsRun = blockRanges.getOrNull(index + 1)?.let { continuesRun(range, it) } != true
      for (span in handler.createSpans(range, currentStyle, bodyTextAttributes, startsRun, endsRun)) {
        // A LineHeightSpan (list-item spacing) must cover only the item's first
        // character so it spaces just the first visual line, not wrapped lines.
        val spanEnd =
          if (span is InputListItemSpacingSpan) {
            (range.start + 1).coerceAtMost(range.end).coerceAtMost(spannable.length)
          } else {
            anchorEnd
          }
        if (span is InputListItemSpacingSpan && spanEnd <= range.start) continue
        spannable.setSpan(span, range.start, spanEnd, flags)
        headerStart(spannable, span)?.let { if (!headerStarts.remove(it)) headerStarts.add(it) }
      }
    }
    if (!isMeasuring) headerStarts.minOrNull()?.let { relayoutFrom(spannable, it) }

    // Colors never change the size of text, so measuring skips them.
    if (!isMeasuring) {
      codeTokenStamper.stamp(spannable, blockRanges, start, end, currentStyle.codeBlockSyntaxColors)
    }
  }

  /**
   * Copy that keeps the current style and body text attributes after this
   * formatter changes them. Handlers are stateless, so only those are copied.
   * [bodyTextAttributes] is only ever replaced, never mutated, so sharing the
   * instance is safe.
   */
  internal fun copy(): InputFormatter =
    InputFormatter(displayDensity, highlightCode = highlightCode).also {
      it.style = style
      it.bodyTextAttributes = bodyTextAttributes
      it.textPaint = textPaint
      it.contentWidth = contentWidth
    }

  internal fun measuring(
    paint: TextPaint,
    contentWidth: Int,
  ): InputFormatter =
    copy().also {
      it.textPaint = paint
      it.contentWidth = contentWidth
      it.isMeasuring = true
    }

  private fun headerStart(
    spannable: Spannable,
    span: Any,
  ): Int? = (span as? InputAdmonitionSpan)?.takeIf { it.startsRun }?.let { spannable.getSpanStart(it) }

  private fun continuesRun(
    above: BlockRange,
    below: BlockRange,
  ): Boolean =
    above.type == below.type &&
      above.end + 1 == below.start &&
      (above.type != BlockType.ADMONITION || above.level == below.level)

  private fun descriptor(
    span: CharacterStyle,
    start: Int,
    end: Int,
  ) = SpanDescriptor(start, end, span::class.java, (span as? MarkdownSpan)?.identity)

  private data class SpanDescriptor(
    val start: Int,
    val end: Int,
    val spanClass: Class<*>,
    val identity: Any?,
  )
}
