package com.swmansion.enriched.markdown.segments

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.os.SystemClock
import android.text.Layout
import android.text.Spannable
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextPaint
import android.text.style.AlignmentSpan
import android.text.style.MetricAffectingSpan
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.animation.DecelerateInterpolator
import android.widget.FrameLayout
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.emoji2.text.EmojiCompat
import com.swmansion.enriched.markdown.accessibility.AccessibilityLabels
import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.parser.MarkdownASTNode.NodeType
import com.swmansion.enriched.markdown.renderer.Renderer
import com.swmansion.enriched.markdown.spans.ImageSpan
import com.swmansion.enriched.markdown.spans.LinkIconSpan
import com.swmansion.enriched.markdown.spans.LinkPillSpan
import com.swmansion.enriched.markdown.spans.SpoilerSpan
import com.swmansion.enriched.markdown.spans.TextBackgroundDrawer
import com.swmansion.enriched.markdown.spoiler.SpoilerCapable
import com.swmansion.enriched.markdown.spoiler.SpoilerOverlayDrawer
import com.swmansion.enriched.markdown.spoiler.SpoilerOverlayMode
import com.swmansion.enriched.markdown.styles.StyleConfig
import com.swmansion.enriched.markdown.styles.TableStyle
import com.swmansion.enriched.markdown.utils.common.BoundsForWidthUtils
import com.swmansion.enriched.markdown.utils.common.findEnrichedMarkdownAncestor
import com.swmansion.enriched.markdown.utils.common.layout.isLayoutRTL
import com.swmansion.enriched.markdown.utils.common.serialization.MarkdownASTSerializer
import com.swmansion.enriched.markdown.utils.text.conversion.HTMLGenerator
import com.swmansion.enriched.markdown.utils.text.extensions.replaceMathSpansWithPlaceholders
import com.swmansion.enriched.markdown.utils.text.span.hasWidthAwareSpans
import com.swmansion.enriched.markdown.utils.text.span.prepareWidthAwareSpans
import com.swmansion.enriched.markdown.utils.text.view.LinkLongPressMovementMethod
import com.swmansion.enriched.markdown.utils.text.view.cancelJSTouchForLinkTap
import com.swmansion.enriched.markdown.views.ContextMenuPopup
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

class TableContainerView(
  context: Context,
  private val styleConfig: StyleConfig,
) : FrameLayout(context),
  BlockSegmentView {
  internal val tableStyle: TableStyle = styleConfig.tableStyle

  override val segmentMarginTop: Int get() = tableStyle.marginTop.toInt()
  override val segmentMarginBottom: Int get() = tableStyle.marginBottom.toInt()
  private val density = resources.displayMetrics.density
  private val isRtl = resources.isLayoutRTL()

  var allowFontScaling = true
  var maxFontSizeMultiplier = 0f
  var onLinkPress: ((String) -> Unit)? = null
  var onLinkLongPress: ((String) -> Unit)? = null
  var accessibilityLabels: AccessibilityLabels = AccessibilityLabels()
    set(value) {
      if (field == value) return
      field = value
      if (rowCount > 0) renderGrid()
    }

  // Runtime-mutable block props read live at menu-open. See DynamicBlockProps.
  var dynamicProps: DynamicBlockProps = DynamicBlockProps()

  private val scrollView =
    OverflowScrollView(context, detectsOverflow = false).apply {
      overScrollMode = View.OVER_SCROLL_NEVER
      importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
      addView(
        GridContainerView(context).apply {
          importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        },
      )
    }
  private val gridContainer get() = scrollView.getChildAt(0) as GridContainerView

  val rowCount: Int get() = rows.size

  fun animateNewRows(
    previousRowCount: Int,
    durationMs: Long,
  ) {
    if (rowCount <= previousRowCount) return
    // By row, not child index: the rows' accessibility overlays come first among the grid's children.
    for (cell in placedCells) {
      if (cell.row < previousRowCount) continue
      cell.view.alpha = 0f
      cell.view
        .animate()
        .alpha(1f)
        .setDuration(durationMs)
        .start()
    }
  }

  fun finishRowFade() {
    for (cell in placedCells) {
      cell.view.animate().cancel()
      cell.view.alpha = 1f
    }
    if (widthsAnimator != null) {
      stopWidthsAnimation()
      placeCells(columnWidths)
    }
  }

  // The cells as placed by [renderGrid], to move while the columns animate and to reuse on the next
  // apply. [data] is null for the blank cells of a short row.
  private class PlacedCell(
    val view: CellBackgroundView,
    val row: Int,
    val column: Int,
    val data: TableCellData?,
    val rowBackground: Int,
  )

  private val placedCells = mutableListOf<PlacedCell>()

  // The last apply's cells by node signature and header flag, for the next apply to reuse: a streamed
  // table is applied again on every chunk, and usually only its last cell changed. A list per key, so
  // that repeated cells are reused too and no two cells share one (their spans hold the view they draw
  // in). Style and font scale changes recreate the whole view, so the cells never outlive their style.
  private var cellPool = HashMap<CellKey, ArrayDeque<TableCellData>>()

  // The last apply's cell keys, by row: which old row each new row continues (see [previousRowIndices]).
  private var rowKeys: List<List<CellKey>> = emptyList()

  internal data class CellKey(
    val signature: Long,
    val isHeader: Boolean,
  )

  // The rows' accessibility overlays, as wide as the table: the scroll view sizes the grid to them.
  private val rowOverlays = mutableListOf<View>()

  // While the columns move to [columnWidths]: what is drawn now.
  private var shownWidths: List<Float>? = null
  private var widthsAnimator: ValueAnimator? = null

  /** The column widths as drawn now: moving from earlier ones while they animate. */
  val shownColumnWidths: List<Float> get() = shownWidths ?: columnWidths

  private val shownTableWidth: Float
    get() = shownWidths?.let { it.sum() + tableStyle.borderWidth } ?: totalTableWidth

  /** Moves the columns from [widths] to the laid-out ones over [durationMs] instead of jumping. */
  fun animateColumnWidths(
    widths: List<Float>,
    durationMs: Long,
  ) {
    if (widths.size != columnWidths.size || widths == columnWidths || durationMs <= 0) return
    stopWidthsAnimation()
    val from = widths
    val to = columnWidths
    shownWidths = from
    placeCells(from)
    widthsAnimator =
      ValueAnimator.ofFloat(0f, 1f).apply {
        duration = durationMs
        interpolator = DecelerateInterpolator(1.5f)
        addUpdateListener { animator ->
          val progress = animator.animatedValue as Float
          val shown = List(to.size) { from[it] + (to[it] - from[it]) * progress }
          shownWidths = if (progress >= 1f) null else shown
          placeCells(shownWidths ?: to)
        }
        start()
      }
  }

  // Where [text] sits across its cell: 0 at the left, 0.5 centred, 1 at the right.
  private fun textAnchor(text: TextView): Float =
    when (Gravity.getAbsoluteGravity(text.gravity, text.layoutDirection) and Gravity.HORIZONTAL_GRAVITY_MASK) {
      Gravity.RIGHT -> 1f
      Gravity.CENTER_HORIZONTAL -> 0.5f
      else -> 0f
    }

  private fun stopWidthsAnimation() {
    widthsAnimator?.removeAllUpdateListeners()
    widthsAnimator?.cancel()
    widthsAnimator = null
    shownWidths = null
  }

  // Lays the placed cells out at [widths]; their text keeps its laid-out width, cut at the cell.
  private fun placeCells(widths: List<Float>) {
    val border = tableStyle.borderWidth
    val tableWidth = widths.sum() + border
    val lefts = FloatArray(widths.size)
    var x = 0f
    for (col in widths.indices) {
      lefts[col] = if (isRtl) tableWidth - border - x - widths[col] else x
      x += widths[col]
    }
    for (cell in placedCells) {
      val params = cell.view.layoutParams as? LayoutParams ?: continue
      params.width = ceil(widths[cell.column] + border).toInt()
      params.leftMargin = ceil(lefts[cell.column]).toInt()
      cell.view.layoutParams = params
      // Text keeps its laid-out width; while its column is narrower it keeps its side.
      val text = cell.view.getChildAt(0) as? TextView ?: continue
      text.translationX = (widths[cell.column] - columnWidths[cell.column]) * textAnchor(text)
    }
    for (overlay in rowOverlays) {
      val params = overlay.layoutParams as? LayoutParams ?: continue
      params.width = ceil(tableWidth).toInt()
      overlay.layoutParams = params
    }
    gridContainer.layoutParams = LayoutParams(ceil(tableWidth).toInt(), ceil(totalTableHeight).toInt())
    // React Native's parents ignore requestLayout: lay the table out again here, at its own size.
    if (width > 0 && height > 0) {
      measure(MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY))
      layout(left, top, right, bottom)
    }
  }

  private var rows: List<List<TableCellData>> = emptyList()
  private var columnCount = 0
  private var columnWidths = emptyList<Float>()
  private var rowHeights = emptyList<Float>()
  private var totalTableWidth = 0f
  private var totalTableHeight = 0f

  init {
    importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
    addView(scrollView, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT))
  }

  fun applyTableNode(tableNode: MarkdownASTNode) {
    val cells =
      tableNode.children.flatMap { section ->
        val isSectionHead = section.type == NodeType.TableHead
        section.children.filter { it.type == NodeType.TableRow }.map { row ->
          row.children.map { cell ->
            val isHeader = isSectionHead || cell.type == NodeType.TableHeaderCell
            cell to CellKey(SegmentSignature.signatureForNode(cell), isHeader)
          }
        }
      }
    val previousPool = cellPool
    // First the cells that stayed in their row keep their own data, and with it what the reader did to
    // them, such as a revealed spoiler. Otherwise a repeated cell could take another one's data, or a row
    // moved by an insert or a delete above it could take the reveals of the row that was there before.
    val previousAt = placedCells.associate { cellPosition(it.row, it.column) to it.data }
    val newRowKeys = cells.map { row -> row.map { it.second } }
    val previousRows = previousRowIndices(rowKeys, newRowKeys)
    rowKeys = newRowKeys
    val kept =
      cells.mapIndexed { rowIndex, row ->
        val previousRow = previousRows[rowIndex]
        row.mapIndexed { column, (_, key) ->
          if (previousRow < 0) return@mapIndexed null
          previousAt[cellPosition(previousRow, column)]?.takeIf { previousPool[key]?.remove(it) == true }
        }
      }
    val nextPool = HashMap<CellKey, ArrayDeque<TableCellData>>()
    rows =
      cells.mapIndexed { rowIndex, row ->
        row.mapIndexed { column, (cell, key) ->
          // The rest reuse what is left: a repeated cell, or a cell whose row moved. A cell's own data with
          // a failed image is rendered again, so the image is asked for again, keeping its reveals.
          val own = kept[rowIndex][column]
          val data =
            when {
              own == null -> previousPool[key]?.removeFirstUntouched() ?: renderCellData(cell, key.isHeader)
              own.hasFailedImage() -> renderCellDataAgain(own, cell, key.isHeader)
              else -> own
            }
          nextPool.getOrPut(key) { ArrayDeque() }.addLast(data)
          data
        }
      }
    cellPool = nextPool

    columnCount = rows.maxOfOrNull { it.size } ?: 0

    val (widths, heights) = measureRows()
    columnWidths = widths
    rowHeights = heights
    totalTableWidth = columnWidths.sum() + tableStyle.borderWidth
    totalTableHeight = rowHeights.sum() + tableStyle.borderWidth

    renderGrid()
    if (isAttachedToWindow) resumeEmojiCompatWait()
  }

  // The column widths and row heights, measuring only the cells no earlier apply measured at these widths.
  private fun measureRows() =
    computeTableDimensions(
      rows.map { row ->
        row.map { it.attributedText }
      },
      styleConfig,
      context,
      rows.map { row -> row.map { it.measure } },
    )

  private fun renderCellData(
    cell: MarkdownASTNode,
    isHeader: Boolean,
  ): TableCellData {
    val align = textAlignmentFromString(cell.getAttribute("align"))
    val plainText = extractPlainText(cell)
    return TableCellData(
      attributedText = renderCellNode(cell, isHeader, align),
      plainText = plainText,
      linkedPlainText = extractPlainText(cell, linksAsMarkdown = true).takeIf { it != plainText },
      markdownText = MarkdownASTSerializer.serializeTableCell(cell),
      isHeader = isHeader,
      alignment = align,
    )
  }

  private fun renderCellNode(
    node: MarkdownASTNode,
    isHeader: Boolean,
    alignment: Layout.Alignment,
  ): Spannable {
    val paragraph = MarkdownASTNode(NodeType.Paragraph, children = node.children)
    val cellParagraphStyle = styleConfig.tableCellParagraphStyle(tableStyle, isHeader)
    return styleConfig
      .withParagraphOverride(cellParagraphStyle) {
        Renderer().apply { configure(styleConfig, context) }.renderContent(listOf(paragraph), onLinkPress, onLinkLongPress)
      }.apply {
        if (isNotEmpty()) {
          if (isHeader) setSpan(HeaderTypefaceSpan(styleConfig.tableHeaderTypeface ?: Typeface.DEFAULT_BOLD), 0, length, 33)
          if (alignment != Layout.Alignment.ALIGN_NORMAL) setSpan(AlignmentSpan.Standard(alignment), 0, length, 33)
          // Waited for once the apply has its new rows: a load finishing meanwhile then updates them too.
          if (isEmojiCompatPending(replaceEmojiWithEmojiCompat(this))) awaitingEmojiCompat = true
        }
      }
  }

  // EmojiCompat, not loaded yet when a cell was built, is awaited: its glyphs then replace the cells' emoji,
  // as an AppCompatTextView would do on its own. The table waits while it is attached; detached, it drops
  // its callback, and picks the wait back up when attached again.
  private var awaitingEmojiCompat = false
  private var emojiCompatCallback: EmojiCompat.InitCallback? = null

  private fun resumeEmojiCompatWait() {
    if (!awaitingEmojiCompat || emojiCompatCallback != null) return
    val state = if (EmojiCompat.isConfigured()) EmojiCompat.get().loadState else EmojiCompat.LOAD_STATE_FAILED
    when {
      state == EmojiCompat.LOAD_STATE_SUCCEEDED -> {
        // It finished while the table was detached.
        awaitingEmojiCompat = false
        showEmojiCompatGlyphs()
      }

      !isEmojiCompatPending(state) -> {
        awaitingEmojiCompat = false
      }

      else -> {
        val callback =
          object : EmojiCompat.InitCallback() {
            override fun onInitialized() {
              if (emojiCompatCallback !== this) return
              emojiCompatCallback = null
              awaitingEmojiCompat = false
              showEmojiCompatGlyphs()
            }

            override fun onFailed(throwable: Throwable?) {
              if (emojiCompatCallback !== this) return
              emojiCompatCallback = null
              awaitingEmojiCompat = false
            }
          }
        emojiCompatCallback = callback
        EmojiCompat.get().registerInitCallback(callback)
      }
    }
  }

  private fun showEmojiCompatGlyphs() {
    if (rows.isEmpty()) return
    rows.forEach { row -> row.forEach { replaceEmojiWithEmojiCompat(it.attributedText) } }
    // The text views hold copies of the cells' text: give them the new one, then measure the cells again.
    for (cell in placedCells) {
      val data = cell.data ?: continue
      (cell.view.getChildAt(0) as? CellTextView)?.let { showCellData(it, data) }
    }
    remeasureForImageLoad()
  }

  override fun onAttachedToWindow() {
    super.onAttachedToWindow()
    resumeEmojiCompatWait()
  }

  override fun onDetachedFromWindow() {
    emojiCompatCallback?.let { EmojiCompat.get().unregisterInitCallback(it) }
    emojiCompatCallback = null
    super.onDetachedFromWindow()
  }

  private fun extractPlainText(
    node: MarkdownASTNode,
    linksAsMarkdown: Boolean = false,
  ): String {
    val text = node.content + node.children.joinToString("") { extractPlainText(it, linksAsMarkdown) }
    return if (linksAsMarkdown &&
      node.type == NodeType.Link
    ) {
      MarkdownASTSerializer.markdownLink(text, node.getAttribute("url") ?: "")
    } else {
      text
    }
  }

  private fun textAlignmentFromString(align: String?): Layout.Alignment =
    when (align) {
      "center" -> Layout.Alignment.ALIGN_CENTER
      "right" -> if (isRtl) Layout.Alignment.ALIGN_NORMAL else Layout.Alignment.ALIGN_OPPOSITE
      "left" -> if (isRtl) Layout.Alignment.ALIGN_OPPOSITE else Layout.Alignment.ALIGN_NORMAL
      else -> Layout.Alignment.ALIGN_NORMAL
    }

  private fun renderGrid() {
    stopWidthsAnimation()
    // A cell keeps its views by position, whether the grid is updated in place or rebuilt (see the reuse below).
    val previousCells = placedCells.associateBy { cellPosition(it.row, it.column) }
    val previousOverlays = rowOverlays.toList()
    // Every row placed has a view for each column, blank cells included.
    val sameColumns = placedCells.size == previousOverlays.size * columnCount
    // Defensive: a render that threw part way leaves the grid's children out of step with the lists.
    val gridMatches = gridContainer.childCount == previousOverlays.size + placedCells.size
    // No row fewer, in the same columns: as a stream adds rows, and as a remeasure or new labels keep them.
    // The views in place stay attached and are moved or resized where needed; a new row's views are added
    // in the order a rebuild would give. Detaching and attaching every cell again on each chunk cost in
    // proportion to the whole table, and cut short what the reader was doing in it: a press, a spoiler
    // being revealed, TalkBack's focus on a row. Otherwise the grid is rebuilt.
    val inPlace = previousOverlays.size <= rows.size && sameColumns && gridMatches
    placedCells.clear()
    rowOverlays.clear()
    if (!inPlace) gridContainer.removeAllViews()
    gridContainer.configure(totalTableWidth, totalTableHeight, tableStyle)

    var yOffset = 0f
    var bodyRowIndex = 0
    val cellLefts = sortedSetOf<Int>()
    val rowTops = sortedSetOf<Int>()

    rows.forEachIndexed { rowIndex, row ->
      val rowHeight = rowHeights[rowIndex]
      val isHeaderRow = row.firstOrNull()?.isHeader == true
      val rowBg =
        when {
          isHeaderRow -> tableStyle.headerBackgroundColor
          bodyRowIndex % 2 == 0 -> tableStyle.rowEvenBackgroundColor
          else -> tableStyle.rowOddBackgroundColor
        }

      var xOffset = if (isRtl) totalTableWidth - tableStyle.borderWidth else 0f
      for (col in 0 until columnCount) {
        val columnWidth = columnWidths[col]

        val cellX =
          if (isRtl) {
            xOffset -= columnWidth
            xOffset
          } else {
            xOffset
          }

        val data = row.getOrNull(col)
        val previous = previousCells[cellPosition(rowIndex, col)]
        // A cell in its place keeps its views, and with them a fade its row started. Unchanged, they are only
        // resized; changed, they show the new text (see [rebindCellText]).
        val reused = previous?.view
        val cellBg =
          if (reused != null) {
            reused.also {
              // Defensive: the row colour follows the position, so it changes only if a body row
              // became a header row.
              if (previous.rowBackground != rowBg) {
                it.configure(rowBg, tableStyle.borderColor, tableStyle.borderWidth, strokesBorder = tableStyle.outerBorder)
                it.invalidate()
              }
              if (previous.data === data) {
                reuseCellText(it, columnWidth, rowHeight)
              } else {
                rebindCellText(it, data, columnWidth, rowHeight)
              }
            }
          } else {
            CellBackgroundView(context).apply {
              configure(rowBg, tableStyle.borderColor, tableStyle.borderWidth, strokesBorder = tableStyle.outerBorder)
              setOnLongClickListener { view -> showContextMenu(view) }
              importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
            }
          }

        val cellWidth = ceil(columnWidth + tableStyle.borderWidth).toInt()
        val cellHeight = ceil(rowHeight + tableStyle.borderWidth).toInt()
        if (inPlace && reused != null) {
          placeChild(cellBg, ceil(cellX).toInt(), ceil(yOffset).toInt(), cellWidth, cellHeight)
        } else {
          gridContainer.addView(
            cellBg,
            LayoutParams(cellWidth, cellHeight).apply {
              leftMargin = ceil(cellX).toInt()
              topMargin = ceil(yOffset).toInt()
            },
          )
        }

        placedCells.add(PlacedCell(cellBg, rowIndex, col, data, rowBg))
        cellLefts.add(ceil(cellX).toInt())
        if (reused == null && col < row.size) addTextToCell(cellBg, row[col], columnWidth, rowHeight)
        if (!isRtl) xOffset += columnWidth
      }

      rowTops.add(ceil(yOffset).toInt())
      placeRowAccessibilityOverlay(
        row,
        rowIndex,
        isHeaderRow,
        yOffset,
        rowHeight,
        if (inPlace) previousOverlays.getOrNull(rowIndex) else null,
      )

      if (!isHeaderRow) bodyRowIndex++
      yOffset += rowHeight
    }
    // The first column and row have no line before them.
    if (!tableStyle.outerBorder) gridContainer.setInnerBorders(cellLefts.drop(1), rowTops.drop(1))
    gridContainer.layoutParams = LayoutParams(ceil(totalTableWidth).toInt(), ceil(totalTableHeight).toInt())
  }

  private fun cellPosition(
    row: Int,
    column: Int,
  ): Long = (row.toLong() shl 32) or column.toLong()

  // For each new row, the old row it continues, or -1. A row unchanged in place continues itself; a row
  // equal to another old row moved there, as rows do when one is inserted or deleted above them;
  // otherwise a row continues the old row in its place, if that one was not taken: a cell of it was
  // edited, as the last row's last cell is while it streams. Not when rows were removed: the old row in
  // that place may be a deleted one, and its revealed spoilers must not pass to the row that took its place.
  private fun previousRowIndices(
    previous: List<List<CellKey>>,
    next: List<List<CellKey>>,
  ): IntArray {
    val result = IntArray(next.size) { -1 }
    val taken = BooleanArray(previous.size)
    next.forEachIndexed { row, keys ->
      if (row < previous.size && previous[row] == keys) {
        result[row] = row
        taken[row] = true
      }
    }
    // Old rows by their keys, for the moved rows to find, in order so that repeated rows keep their order.
    val byKeys = HashMap<List<CellKey>, ArrayDeque<Int>>()
    previous.forEachIndexed { row, keys -> if (!taken[row]) byKeys.getOrPut(keys) { ArrayDeque() }.addLast(row) }
    next.forEachIndexed { row, keys ->
      if (result[row] >= 0) return@forEachIndexed
      val moved = byKeys[keys]?.removeFirstOrNull() ?: return@forEachIndexed
      result[row] = moved
      taken[moved] = true
    }
    if (next.size < previous.size) return result
    next.indices.forEach { row ->
      if (result[row] < 0 && row < previous.size && !taken[row]) {
        result[row] = row
        taken[row] = true
      }
    }
    return result
  }

  // The first cell that shows what a fresh render would: not one whose spoiler the reader revealed, which
  // must not pass to another cell.
  private fun ArrayDeque<TableCellData>.removeFirstUntouched(): TableCellData? {
    val index =
      indexOfFirst { data ->
        val text = data.attributedText
        text.getSpans(0, text.length, SpoilerSpan::class.java).none { it.revealed || it.revealing } && !data.hasFailedImage()
      }
    return if (index >= 0) removeAt(index) else null
  }

  // A cell with an image that failed to load is rendered again rather than reused: its new image span asks
  // for the image again, as every chunk did before cells were reused. Once the stream ends, no more tries.
  private fun TableCellData.hasFailedImage(): Boolean =
    attributedText.getSpans(0, attributedText.length, ImageSpan::class.java).any { it.hasFailed }

  // The same content rendered again, with the spoilers the reader revealed in it still revealed.
  private fun renderCellDataAgain(
    previous: TableCellData,
    cell: MarkdownASTNode,
    isHeader: Boolean,
  ): TableCellData =
    renderCellData(cell, isHeader).also { SpoilerOverlayDrawer.carryOverReveals(previous.attributedText, it.attributedText) }

  private fun placeRowAccessibilityOverlay(
    row: List<TableCellData>,
    rowIndex: Int,
    isHeaderRow: Boolean,
    yOffset: Float,
    rowHeight: Float,
    // The row's overlay, still in the grid, to update rather than replace.
    kept: View?,
  ) {
    val joinedContent = row.joinToString(", ") { it.plainText }
    val description =
      accessibilityLabels.tableRow
        .replace("{n}", (rowIndex + 1).toString())
        .replace("{content}", joinedContent)

    val overlayWidth = ceil(totalTableWidth).toInt()
    val overlayHeight = ceil(rowHeight + tableStyle.borderWidth).toInt()
    if (kept != null) {
      if (kept.contentDescription != description) kept.contentDescription = description
      if (ViewCompat.isAccessibilityHeading(kept) != isHeaderRow) ViewCompat.setAccessibilityHeading(kept, isHeaderRow)
      placeChild(kept, 0, ceil(yOffset).toInt(), overlayWidth, overlayHeight)
      rowOverlays.add(kept)
      return
    }

    val overlay =
      View(context).apply {
        isClickable = false
        isLongClickable = false
        isFocusable = true
        ViewCompat.setScreenReaderFocusable(this, true)
        importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
        contentDescription = description
        if (isHeaderRow) ViewCompat.setAccessibilityHeading(this, true)
      }
    rowOverlays.add(overlay)
    gridContainer.addView(
      overlay,
      0,
      LayoutParams(overlayWidth, overlayHeight).apply {
        leftMargin = 0
        topMargin = ceil(yOffset).toInt()
      },
    )
  }

  // Moves or resizes a view already in the grid; unchanged, it is left alone, as setting its layout
  // params asks for a layout pass.
  private fun placeChild(
    view: View,
    left: Int,
    top: Int,
    width: Int,
    height: Int,
  ) {
    val params = view.layoutParams as? LayoutParams ?: return
    if (params.leftMargin == left && params.topMargin == top && params.width == width && params.height == height) return
    params.leftMargin = left
    params.topMargin = top
    params.width = width
    params.height = height
    view.layoutParams = params
  }

  private fun addTextToCell(
    container: CellBackgroundView,
    data: TableCellData,
    width: Float,
    height: Float,
  ) {
    val cellTextView = CellTextView(context).apply { setOnLongClickListener { view -> showContextMenu(view) } }
    val horizontalPadding = tableStyle.cellPaddingHorizontal
    val verticalPadding = tableStyle.cellPaddingVertical
    container.addView(
      cellTextView,
      LayoutParams(
        (width - horizontalPadding * 2).toInt().coerceAtLeast(1),
        (height - verticalPadding * 2).toInt().coerceAtLeast(1),
      ).apply {
        leftMargin = ceil(horizontalPadding).toInt()
        topMargin = ceil(verticalPadding).toInt()
      },
    )
    showCellData(cellTextView, data)
  }

  private fun showCellData(
    cellTextView: CellTextView,
    data: TableCellData,
  ) {
    cellTextView.apply {
      applyCellText(data.attributedText, dynamicProps.spoilerOverlay)
      textSize = tableStyle.fontSize / resources.displayMetrics.scaledDensity
      typeface = if (data.isHeader) styleConfig.tableHeaderTypeface else styleConfig.tableTypeface
      setTextColor(if (data.isHeader) tableStyle.headerTextColor else tableStyle.color)
      gravity =
        when (data.alignment) {
          Layout.Alignment.ALIGN_CENTER -> Gravity.CENTER_HORIZONTAL
          Layout.Alignment.ALIGN_OPPOSITE -> Gravity.END
          else -> Gravity.START
        }
    }
    data.attributedText
      .getSpans(0, data.attributedText.length, ImageSpan::class.java)
      .forEach { span -> span.registerTextView(cellTextView) { scheduleImageRemeasure() } }
    LinkPillSpan.registerView(data.attributedText, cellTextView) { scheduleImageRemeasure() }
    LinkIconSpan.registerView(data.attributedText, cellTextView) { scheduleImageRemeasure() }
  }

  // A cell in its place whose content changed (the cell a stream is writing into) keeps its views and
  // shows the new text: building a cell's views was most of a streamed chunk's cost. A cell that became
  // blank, or stopped being blank, drops or gets its text view.
  private fun rebindCellText(
    container: CellBackgroundView,
    data: TableCellData?,
    width: Float,
    height: Float,
  ) {
    val text = container.getChildAt(0) as? CellTextView
    when {
      data == null -> {
        if (text != null) container.removeView(text)
      }

      text == null -> {
        addTextToCell(container, data, width, height)
      }

      else -> {
        cancelLinkTouch(text)
        reuseCellText(container, width, height)
        showCellData(text, data)
      }
    }
  }

  // A cell whose content changes under a finger on a link or spoiler stops that press, as taking the cell
  // off the grid did: a long-press still pending would otherwise fire for a link no longer shown. A cell
  // that did not change keeps its press.
  private fun cancelLinkTouch(text: CellTextView) {
    val movement = text.movementMethod as? LinkLongPressMovementMethod ?: return
    if (!movement.isLinkTouchActive) return
    val now = SystemClock.uptimeMillis()
    val cancel = MotionEvent.obtain(now, now, MotionEvent.ACTION_CANCEL, 0f, 0f, 0)
    text.dispatchTouchEvent(cancel)
    cancel.recycle()
  }

  // A reused cell keeps its text view: a column that widened or a row that grew only resizes it.
  private fun reuseCellText(
    container: CellBackgroundView,
    width: Float,
    height: Float,
  ) {
    val text = container.getChildAt(0) as? CellTextView ?: return
    // A column animation stopped part way leaves its offset; the grid is placed at its final widths.
    text.translationX = 0f
    val params = text.layoutParams as LayoutParams
    val textWidth = (width - tableStyle.cellPaddingHorizontal * 2).toInt().coerceAtLeast(1)
    val textHeight = (height - tableStyle.cellPaddingVertical * 2).toInt().coerceAtLeast(1)
    if (params.width == textWidth && params.height == textHeight) return
    params.width = textWidth
    params.height = textHeight
    text.layoutParams = params
  }

  private var imageRemeasurePending = false

  private fun scheduleImageRemeasure() {
    if (imageRemeasurePending) return
    imageRemeasurePending = true
    post {
      imageRemeasurePending = false
      remeasureForImageLoad()
    }
  }

  private fun remeasureForImageLoad() {
    if (rows.isEmpty()) return
    // An image or chip resized in place: every cell is measured again.
    rows.forEach { row -> row.forEach { it.measure.reset() } }
    val (widths, heights) = measureRows()
    if (widths == columnWidths && heights == rowHeights) return

    columnWidths = widths
    rowHeights = heights
    totalTableWidth = columnWidths.sum() + tableStyle.borderWidth
    totalTableHeight = rowHeights.sum() + tableStyle.borderWidth
    renderGrid()
    requestLayout()

    findEnrichedMarkdownAncestor()?.onImageLayoutChanged()
  }

  override fun onMeasure(
    widthSpec: Int,
    heightSpec: Int,
  ) {
    val measuredWidth = MeasureSpec.getSize(widthSpec)
    val measuredHeight = ceil(totalTableHeight).toInt()
    scrollView.measure(
      MeasureSpec.makeMeasureSpec(measuredWidth, MeasureSpec.EXACTLY),
      MeasureSpec.makeMeasureSpec(measuredHeight, MeasureSpec.EXACTLY),
    )
    setMeasuredDimension(measuredWidth, measuredHeight)
  }

  override fun onLayout(
    changed: Boolean,
    left: Int,
    top: Int,
    right: Int,
    bottom: Int,
  ) {
    val viewWidth = right - left
    val tableWidth = shownTableWidth
    val overhang = max(ceil(tableStyle.horizontalOverflow.toDouble()).toInt(), 0)
    val contentWidth = viewWidth - overhang * 2
    val tableOverflows = tableWidth > contentWidth

    scrollView.setPadding(overhang, 0, overhang, 0)
    scrollView.clipToPadding = !tableOverflows
    scrollView.setOverflows(tableOverflows)

    scrollView.layout(0, 0, viewWidth, bottom - top)

    gridContainer.translationX =
      if (tableStyle.align.isNotEmpty() && !tableOverflows) {
        val freeSpace = max(contentWidth - tableWidth, 0f)
        val desiredLeft =
          overhang +
            when (tableStyle.align) {
              "center" -> freeSpace / 2f
              "right" -> freeSpace
              else -> 0f
            }
        desiredLeft - gridContainer.left
      } else {
        0f
      }

    if (isRtl) {
      val effectiveWidth = if (tableOverflows) contentWidth.toFloat() else viewWidth.toFloat()
      if (tableWidth > effectiveWidth) {
        scrollView.scrollTo((tableWidth - effectiveWidth).toInt(), 0)
      }
    }
  }

  private fun showContextMenu(anchor: View): Boolean {
    if (!dynamicProps.enableBlockContextMenu) return false
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    ContextMenuPopup.show(anchor, this) {
      item(ContextMenuPopup.Icon.COPY, dynamicProps.copyLabel) {
        val linksAsMarkdown = dynamicProps.copiesLinksAsMarkdown
        val plainText =
          rows.joinToString("\n") { row ->
            row.joinToString("\t") { (if (linksAsMarkdown) it.linkedPlainText else null) ?: it.plainText }
          }
        if (plainText.isNotEmpty()) {
          val displayMetrics = context.resources.displayMetrics
          val tableRows =
            rows.map { row ->
              row.map { cell -> Triple(cell.attributedText as CharSequence, cell.isHeader, cell.alignment) }
            }
          val html = HTMLGenerator.generateTableHTML(tableRows, styleConfig, displayMetrics.scaledDensity, displayMetrics.density)
          clipboard.setPrimaryClip(ClipData.newHtmlText("Table", plainText, html))
        }
      }
      item(ContextMenuPopup.Icon.DOCUMENT, dynamicProps.copyAsMarkdownLabel) {
        // Built here, not on every apply: a streamed table is applied on every chunk.
        val tableMarkdown = buildMarkdownFromRows()
        if (tableMarkdown.isNotEmpty()) clipboard.setPrimaryClip(ClipData.newPlainText("Table", tableMarkdown))
      }
    }
    return true
  }

  private fun buildMarkdownFromRows(): String =
    rows.joinToString("") { row ->
      val line = "| ${row.joinToString(" | ") { it.markdownText }} |\n"
      if (row.firstOrNull()?.isHeader == true) {
        val sep = "| ${row.joinToString(" | ") {
          when (it.alignment) {
            Layout.Alignment.ALIGN_CENTER -> ":---:"
            Layout.Alignment.ALIGN_OPPOSITE -> "---:"
            else -> "---"
          }
        }} |\n"
        line + sep
      } else {
        line
      }
    }

  /**
   * One view's table cells as its last document measure rendered and measured them, kept by content and
   * column: a table measured again, as when its document is appended to without `streaming` or measured
   * at another width, renders and measures only the cells it has not seen, rather than every cell each
   * time. A measure keeps the cells it used and drops the rest, so what stays is one document's cells.
   * Cells with images, link pills or link icons are not kept: they change size as they load. A cell is
   * kept per column, as a value repeated across columns ("Yes", an empty cell) is laid out at each one's
   * width. Locked on itself while a table is measured with it. Two measures of one view at once share
   * these: the second may drop cells the first had yet to use, which only renders them again. Cells no
   * measure used are let go once none is running ([finishDocument]), not held until the next measure.
   */
  class MeasuredCells private constructor(
    private val key: Any,
  ) {
    private var previous = HashMap<MeasuredCellKey, MeasuredCell>()
    private var current = HashMap<MeasuredCellKey, MeasuredCell>()

    // Document measures started and not yet finished.
    private var running = 0

    // A document measure starts: the cells the last one used stay available to it, until it uses them.
    @Synchronized
    private fun startDocument() {
      previous = current
      current = HashMap()
      running++
    }

    /**
     * A document measure started by [forDocument] is done, finished or failed. Once no measure of the
     * view is running, the cells none of them used are let go: a table removed or cut short does not
     * keep its rendered cells while the view is not measured again.
     */
    @Synchronized
    fun finishDocument() {
      if (running > 0 && --running == 0) previous = HashMap()
    }

    @Synchronized
    internal fun take(key: MeasuredCellKey): MeasuredCell? = current[key] ?: previous.remove(key)?.also { current[key] = it }

    @Synchronized
    internal fun put(
      key: MeasuredCellKey,
      cell: MeasuredCell,
    ) {
      current[key] = cell
    }

    companion object {
      /**
       * The cells of view [id] for a document measure with [key] (what besides the markdown lays it out:
       * its style, font scale, density and direction). Another key starts over, with cells of its own: a
       * measure still running with the old ones keeps them to itself. Pair each with [finishDocument].
       */
      fun forDocument(
        cells: ConcurrentHashMap<Int, MeasuredCells>,
        id: Int,
        key: Any,
      ): MeasuredCells {
        // EmojiCompat finishing its load changes how the cells' emoji are drawn and measured.
        val full = key to (if (EmojiCompat.isConfigured()) EmojiCompat.get().loadState else -1)
        return requireNotNull(cells.compute(id) { _, kept -> kept?.takeIf { it.key == full } ?: MeasuredCells(full) })
          .also { it.startDocument() }
      }
    }
  }

  internal data class MeasuredCellKey(
    val cell: CellKey,
    val column: Int,
  )

  internal class MeasuredCell(
    val text: Spannable,
    val measure: CellMeasure,
  )

  companion object {
    /**
     * Draws emoji the system font lacks (on older Android versions) with EmojiCompat's glyphs, as an
     * AppCompatTextView would: cells are plain text views (see [CellTextView]). Done on the text itself, so
     * the measures and the cell lay out the same glyphs. Returns EmojiCompat's load state, or -1 when it is
     * not set up.
     */
    internal fun replaceEmojiWithEmojiCompat(text: Spannable): Int {
      if (text.isEmpty() || !EmojiCompat.isConfigured()) return -1
      val emojiCompat = EmojiCompat.get()
      val state = emojiCompat.loadState
      if (state == EmojiCompat.LOAD_STATE_SUCCEEDED) emojiCompat.process(text)
      return state
    }

    // Not loaded yet: still loading, or not started (EmojiCompat's initializer starts it after a delay).
    private fun isEmojiCompatPending(state: Int): Boolean =
      state == EmojiCompat.LOAD_STATE_LOADING || state == EmojiCompat.LOAD_STATE_DEFAULT

    private class HeaderTypefaceSpan(
      private val typeface: Typeface,
    ) : MetricAffectingSpan() {
      override fun updateDrawState(paint: TextPaint) {
        paint.typeface = typeface
      }

      override fun updateMeasureState(paint: TextPaint) {
        paint.typeface = typeface
      }
    }

    private fun cellHasBlockImage(text: CharSequence): Boolean {
      val spanned = text as? Spanned ?: return false
      return spanned.getSpans(0, spanned.length, ImageSpan::class.java).any { !it.isInline }
    }

    // A cell's measurements, kept with its data from one apply to the next. The height is kept for the
    // last width only: measuring sizes the cell's images and chips for that width, so a hit must mean
    // they are still sized for it.
    internal class CellMeasure {
      var effectiveWidth = Float.NaN
      var heightWidth = -1
      var height = 0f

      fun reset() {
        effectiveWidth = Float.NaN
        heightWidth = -1
      }
    }

    private fun computeTableDimensions(
      texts: List<List<CharSequence>>,
      config: StyleConfig,
      context: Context,
      // Per cell, like [texts]: what earlier applies measured, filled in by this one.
      measures: List<List<CellMeasure>>? = null,
    ): Pair<List<Float>, List<Float>> {
      val style = config.tableStyle
      val density = context.resources.displayMetrics.density
      val (minColumnWidth, maxColumnWidth) = 60f * density to 300f * density
      val (horizontalPadding, verticalPadding) = style.cellPaddingHorizontal * 2 to style.cellPaddingVertical * 2
      val paint =
        TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
          textSize = style.fontSize
          typeface = config.tableTypeface
        }

      val columnWidths = FloatArray(texts.maxOfOrNull { it.size } ?: 0)
      texts.forEachIndexed { rowIndex, row ->
        row.forEachIndexed { colIndex, cellText ->
          val measure = measures?.get(rowIndex)?.get(colIndex)
          val effectiveWidth =
            measure?.effectiveWidth?.takeUnless { it.isNaN() } ?: run {
              // Block images are sized in the row pass below, once the column width is known. A
              // failure chip is sized now, or it keeps the width of the column it failed in.
              prepareWidthAwareSpans(cellText, maxColumnWidth.toInt(), includeBlockImages = false)
              val layout =
                StaticLayout.Builder
                  .obtain(cellText, 0, cellText.length, paint, maxColumnWidth.toInt())
                  .setIncludePad(false)
                  .apply { BoundsForWidthUtils.applyTo(this) }
                  .build()
              val textWidth: Float = (0 until layout.lineCount).maxOfOrNull { line -> layout.getLineWidth(line) } ?: 0f
              (if (cellHasBlockImage(cellText)) maxColumnWidth else ceil(textWidth)).also { measure?.effectiveWidth = it }
            }
          columnWidths[colIndex] =
            max(columnWidths[colIndex], min(max(effectiveWidth + horizontalPadding, minColumnWidth), maxColumnWidth + horizontalPadding))
        }
      }

      val rowHeights =
        texts.mapIndexed { rowIndex, row ->
          row
            .mapIndexed { colIndex, cellText ->
              val contentWidth = (columnWidths[colIndex] - horizontalPadding).toInt().coerceAtLeast(1)
              val cached = measures?.get(rowIndex)?.get(colIndex)
              if (cached != null && cached.heightWidth == contentWidth) {
                cached.height
              } else {
                prepareWidthAwareSpans(cellText, contentWidth)
                val layout =
                  StaticLayout.Builder
                    .obtain(
                      cellText,
                      0,
                      cellText.length,
                      paint,
                      contentWidth,
                    ).setIncludePad(false)
                    .apply { BoundsForWidthUtils.applyTo(this) }
                    .build()
                (ceil(layout.height.toFloat()) + verticalPadding).also {
                  cached?.heightWidth = contentWidth
                  cached?.height = it
                }
              }
            }.maxOfOrNull { it } ?: 0f
        }
      return columnWidths.toList() to rowHeights
    }

    fun measureTableNodeHeight(
      node: MarkdownASTNode,
      config: StyleConfig,
      context: Context,
      // The view's cells from earlier measures; without it, every cell is rendered and measured.
      measuredCells: MeasuredCells? = null,
    ): Float {
      val tableStyle = config.tableStyle
      val headerTypeface = config.tableHeaderTypeface ?: Typeface.DEFAULT_BOLD

      fun render(
        cell: MarkdownASTNode,
        isHeader: Boolean,
      ): Spannable {
        val paragraph = MarkdownASTNode(NodeType.Paragraph, children = cell.children)
        val cellParagraphStyle = config.tableCellParagraphStyle(tableStyle, isHeader)
        val styledText =
          config.withParagraphOverride(cellParagraphStyle) {
            Renderer()
              .apply { configure(config, context) }
              .renderContent(listOf(paragraph), null, null)
          }
        styledText.replaceMathSpansWithPlaceholders(context)
        if (isHeader && styledText.isNotEmpty()) {
          styledText.setSpan(HeaderTypefaceSpan(headerTypeface), 0, styledText.length, 33)
        }
        // As the cells draw it (see renderCellNode).
        replaceEmojiWithEmojiCompat(styledText)
        return styledText
      }

      fun measureWith(cells: MeasuredCells?): Float {
        val rows =
          node.children.flatMap { section ->
            section.children.filter { it.type == NodeType.TableRow }.map { row ->
              row.children.mapIndexed { column, cell ->
                val isHeader = section.type == NodeType.TableHead || cell.type == NodeType.TableHeaderCell
                val key = MeasuredCellKey(CellKey(SegmentSignature.signatureForNode(cell), isHeader), column)
                cells?.take(key) ?: MeasuredCell(render(cell, isHeader), CellMeasure()).also {
                  if (cells != null && !changesSizeAsItLoads(it.text)) cells.put(key, it)
                }
              }
            }
          }
        if (rows.isEmpty()) return 0f
        val texts = rows.map { row -> row.map { it.text } }
        val measures = rows.map { row -> row.map { it.measure } }
        val (_, heights) = computeTableDimensions(texts, config, context, measures)
        return heights.sum() + tableStyle.borderWidth
      }

      // Its cells' measurements are filled in as the table is measured: one measure at a time.
      return if (measuredCells == null) measureWith(null) else synchronized(measuredCells) { measureWith(measuredCells) }
    }

    private fun changesSizeAsItLoads(text: Spanned): Boolean =
      hasWidthAwareSpans(text) || text.getSpans(0, text.length, LinkIconSpan::class.java).isNotEmpty()
  }

  private class GridContainerView(
    context: Context,
  ) : FrameLayout(context) {
    private var radius = 0f
    private var drawsOuterBorder = true
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val path = Path()
    private val rect = RectF()
    private var innerColumnLefts = emptyList<Int>()
    private var innerRowTops = emptyList<Int>()
    private val innerBorders = Path()
    private val innerBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }

    init {
      layoutDirection = View.LAYOUT_DIRECTION_LTR
    }

    fun configure(
      tableWidth: Float,
      tableHeight: Float,
      style: TableStyle,
    ) {
      radius = style.borderRadius
      drawsOuterBorder = style.outerBorder
      paint.color = style.borderColor
      paint.strokeWidth = style.borderWidth
      innerBorderPaint.color = style.borderColor
      innerColumnLefts = emptyList()
      innerRowTops = emptyList()
    }

    /**
     * The lines between cells, where the cell strokes would put them, filled as one path: a translucent borderColor
     * is then blended once where two lines cross, not once per cell edge.
     */
    fun setInnerBorders(
      columnLefts: List<Int>,
      rowTops: List<Int>,
    ) {
      innerColumnLefts = columnLefts
      innerRowTops = rowTops
    }

    private fun drawInnerBorders(canvas: Canvas) {
      val lineWidth = paint.strokeWidth
      if (lineWidth <= 0f) return
      innerBorders.reset()
      innerColumnLefts.forEach { left ->
        innerBorders.addRect(left.toFloat(), 0f, left + lineWidth, height.toFloat(), Path.Direction.CW)
      }
      innerRowTops.forEach { top ->
        innerBorders.addRect(0f, top.toFloat(), width.toFloat(), top + lineWidth, Path.Direction.CW)
      }
      canvas.drawPath(innerBorders, innerBorderPaint)
    }

    override fun dispatchDraw(canvas: Canvas) {
      rect.set(0f, 0f, width.toFloat(), height.toFloat())
      if (radius > 0f) {
        path.apply {
          reset()
          addRoundRect(rect, radius, radius, Path.Direction.CW)
        }
        canvas.save()
        canvas.clipPath(path)
        super.dispatchDraw(canvas)
        if (!drawsOuterBorder) drawInnerBorders(canvas)
        canvas.restore()
        if (drawsOuterBorder) {
          val halfStroke = paint.strokeWidth / 2
          rect.inset(halfStroke, halfStroke)
          canvas.drawRoundRect(rect, radius, radius, paint)
        }
      } else {
        super.dispatchDraw(canvas)
        if (drawsOuterBorder) canvas.drawRect(rect, paint) else drawInnerBorders(canvas)
      }
    }
  }

  private class CellBackgroundView(
    context: Context,
  ) : FrameLayout(context) {
    private val backgroundPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private var strokesBorder = true

    fun configure(
      backgroundColor: Int,
      borderColor: Int,
      borderWidth: Float,
      strokesBorder: Boolean = true,
    ) {
      backgroundPaint.color = backgroundColor
      borderPaint.color = borderColor
      borderPaint.strokeWidth = borderWidth
      this.strokesBorder = strokesBorder
    }

    override fun dispatchDraw(canvas: Canvas) {
      canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), backgroundPaint)
      if (strokesBorder && borderPaint.strokeWidth > 0f) {
        val halfStroke = borderPaint.strokeWidth / 2
        canvas.drawRect(halfStroke, halfStroke, width.toFloat() - halfStroke, height.toFloat() - halfStroke, borderPaint)
      }
      super.dispatchDraw(canvas)
    }
  }

  // A plain TextView: a streamed table builds a text view for every cell of every row that arrives, and
  // AppCompatTextView's theme lookups made each one about 2.5 times as costly. The cell sets its own
  // size, typeface, colour and gravity. The one thing AppCompat added that cells used, EmojiCompat's
  // glyphs, is applied to the cell's text where it is built (see [replaceEmojiWithEmojiCompat]), and again
  // if EmojiCompat finishes loading later (see [resumeEmojiCompatWait]).
  @SuppressLint("AppCompatCustomView")
  private class CellTextView(
    context: Context,
  ) : TextView(context),
    SpoilerCapable {
    override var spoilerOverlayDrawer: SpoilerOverlayDrawer? = null
      private set

    override var spoilerOverlay: SpoilerOverlayMode = SpoilerOverlayMode.PARTICLES
      set(value) {
        if (field == value) return
        field = value
        spoilerOverlayDrawer?.overlayMode = value
      }

    fun applyCellText(
      styledText: CharSequence,
      overlay: SpoilerOverlayMode,
    ) {
      spoilerOverlay = overlay
      text = styledText
      spoilerOverlayDrawer = SpoilerOverlayDrawer.setupIfNeeded(this, styledText, spoilerOverlayDrawer, spoilerOverlay)
    }

    override fun onDetachedFromWindow() {
      // Kept, not cleared: the next draw after reattaching picks the animation back up.
      spoilerOverlayDrawer?.stop()
      super.onDetachedFromWindow()
    }

    init {
      setPadding(0, 0, 0, 0)
      includeFontPadding = false
      BoundsForWidthUtils.applyTo(this)
      movementMethod = LinkLongPressMovementMethod.createInstance()
      layoutDirection = View.LAYOUT_DIRECTION_LOCALE
      textDirection = View.TEXT_DIRECTION_LOCALE
      importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
      val result = super.onTouchEvent(event)
      if (event.action == MotionEvent.ACTION_DOWN) cancelJSTouchForLinkTap(event)
      return result
    }

    // Made on first draw: setText runs from the TextView constructor, before fields are set.
    private var textBackgrounds: TextBackgroundDrawer? = null

    override fun setText(
      text: CharSequence?,
      type: BufferType?,
    ) {
      textBackgrounds?.invalidateFrom(0)
      super.setText(text, type)
    }

    override fun onDraw(canvas: Canvas) {
      val drawer = textBackgrounds ?: TextBackgroundDrawer().also { textBackgrounds = it }
      drawer.draw(canvas, this)
      super.onDraw(canvas)
      spoilerOverlayDrawer?.draw(canvas)
    }
  }

  private class TableCellData(
    val attributedText: Spannable,
    val plainText: String,
    // plainText with links as `[label](url)`, for `copyLinksAs: 'markdown'`; null when that changes nothing.
    val linkedPlainText: String?,
    val markdownText: String,
    val isHeader: Boolean,
    val alignment: Layout.Alignment,
  ) {
    // Kept with the cell, so an apply that reuses it skips measuring it again.
    val measure = CellMeasure()
  }
}
