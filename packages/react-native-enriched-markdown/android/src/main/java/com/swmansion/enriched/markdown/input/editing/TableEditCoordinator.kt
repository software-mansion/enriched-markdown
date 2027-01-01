package com.swmansion.enriched.markdown.input.editing

import com.swmansion.enriched.markdown.input.formatting.BlockStore
import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType
import com.swmansion.enriched.markdown.input.model.MAX_TABLE_SIZE
import com.swmansion.enriched.markdown.input.model.TABLE_CELL_SEPARATOR
import com.swmansion.enriched.markdown.input.model.TableAlignment
import com.swmansion.enriched.markdown.input.model.TableCell
import com.swmansion.enriched.markdown.input.model.TableLine
import com.swmansion.enriched.markdown.input.model.alignmentsForColumns
import com.swmansion.enriched.markdown.input.model.cellAt
import com.swmansion.enriched.markdown.input.model.cellByIndex
import com.swmansion.enriched.markdown.input.model.cellCount
import com.swmansion.enriched.markdown.input.model.cellRanges
import com.swmansion.enriched.markdown.input.model.emptyRowText
import com.swmansion.enriched.markdown.input.model.isBlank
import com.swmansion.enriched.markdown.input.model.isEmptyRow
import com.swmansion.enriched.markdown.input.model.lastCell

class TextEdit(
  val start: Int,
  val end: Int,
  val text: String,
)

sealed class TableAction {
  class MoveCaret(
    val offset: Int,
  ) : TableAction()

  class Change(
    val edits: List<TextEdit> = emptyList(),
    val cleared: TableLine? = null,
    val finish: (CharSequence) -> Int?,
  ) : TableAction()
}

class TablePosition(
  val rows: List<TableLine>,
  val rowIndex: Int,
  val cell: TableCell,
  val columns: Int,
  val alignments: String,
) {
  val row: TableLine get() = rows[rowIndex]
}

class TableEditCoordinator(
  private val blockStore: BlockStore,
) {
  fun isTableRowAt(
    text: CharSequence,
    position: Int,
  ): Boolean = rowBlockStartingAt(lineAt(text, position).start) != null

  fun tableAt(
    text: CharSequence,
    position: Int,
  ): TablePosition? {
    val line = lineAt(text, position)
    val block = rowBlockStartingAt(line.start) ?: return null
    val rows = ArrayDeque<TableLine>()
    rows.add(line)
    var row = line
    while (row.start > 0) {
      row = lineAt(text, row.start - 1)
      if (rowBlockStartingAt(row.start) == null) break
      rows.addFirst(row)
    }
    val rowIndex = rows.size - 1
    row = line
    while (row.end < text.length) {
      row = lineAt(text, row.end + 1)
      if (rowBlockStartingAt(row.start) == null) break
      rows.addLast(row)
    }
    val columns = rows.maxOf { cellCount(text, it) }
    return TablePosition(rows, rowIndex, cellAt(text, line, position), columns, alignmentsForColumns(block.alignments, columns))
  }

  internal fun tableCellAt(
    text: CharSequence,
    position: Int,
  ): TableCell? {
    val line = lineAt(text, position)
    return if (rowBlockStartingAt(line.start) == null) null else cellAt(text, line, position)
  }

  fun touchesOnlyTableRows(
    text: CharSequence,
    selStart: Int,
    selEnd: Int,
  ): Boolean {
    var line = lineAt(text, selStart)
    while (true) {
      if (rowBlockStartingAt(line.start) == null) return false
      if (line.end >= selEnd || line.end >= text.length) return true
      line = lineAt(text, line.end + 1)
    }
  }

  fun staysOutOfTable(
    text: CharSequence,
    caret: Int,
    direction: Int,
  ): Boolean {
    val line = lineAt(text, caret)
    val atEdge = if (direction < 0) caret == line.start else caret == line.end
    val beside = caret + direction
    if (!atEdge || beside < 0 || beside > text.length || !isTableRowAt(text, beside)) return false
    return !isSpareLine(text, line)
  }

  fun deleteFromCaret(
    text: CharSequence,
    start: Int,
    end: Int,
    caret: Int,
  ): TableAction.Change? {
    val cells = selectedCells(text, start, end) ?: return null
    val deleted = cells.firstOrNull { caret <= it.end } ?: cells.last()
    val stepsBack = deleted.length == 0 && deleted.start == end
    return TableAction.Change(deletions(listOf(deleted))) { if (stepsBack) end - 1 else deleted.start }
  }

  fun replaceSelection(
    text: CharSequence,
    start: Int,
    end: Int,
    insertsText: Boolean,
  ): TableAction.Change? {
    val first = lineAt(text, start)
    if (end <= first.end) return selectedCells(text, start, end)?.let { cells -> TableAction.Change(deletions(cells)) { start } }
    val last = lineAt(text, end)
    val table = tableAt(text, start)?.rows
    val endsInRow = rowBlockStartingAt(last.start) != null
    if (table == null && !endsInRow) return null
    if (!insertsText && end == start + 1 && (isSpareLine(text, first) || isSpareLine(text, last))) return null

    val coversFirst = isBlank(text, first.start, start)
    val becomesText =
      insertsText && table != null && coversFirst && first.start == table.first().start && end >= table.last().end
    val keepsFirst = table == null || !coversFirst || (insertsText && (!becomesText || endsInRow))
    val keepsLast = !endsInRow || end < last.end
    val keepsFirstCells = keepsFirst && table != null && !becomesText
    val keepsLastCells = keepsLast && endsInRow
    val rowAbove = if (keepsFirst) keepsFirstCells else hasRowAbove(text, first)
    val rowBelow = if (keepsLast) keepsLastCells else hasRowBelow(text, last)
    val isOneTable = table != null && table.last().end >= last.end
    val keepsTablesApart = rowAbove && rowBelow && !isOneTable

    var from = if (keepsFirst || insertsText) start else first.start
    var to = if (keepsLast) end else last.end
    var lineBreaks = 0
    if (keepsFirst && keepsLast) lineBreaks++
    if (keepsFirst || keepsLast) {
      if (keepsTablesApart) lineBreaks++
    } else if (!keepsTablesApart) {
      if (rowBelow) {
        to++
      } else if (rowAbove) {
        from--
      }
    }

    val keptLineBreaks = listOf(first.end, last.start - 1).take(lineBreaks)
    val kept =
      (from until to).filter {
        it in keptLineBreaks ||
          (text[it] == TABLE_CELL_SEPARATOR && ((keepsFirstCells && it < first.end) || (keepsLastCells && it >= last.start)))
      }
    val edits = deletions((listOf(from - 1) + kept).zip(kept + to) { before, after -> TableLine(before + 1, after) })
    val firstBlock = blockStore.blockStartingAt(first.start)?.takeIf { keepsFirst && !becomesText }
    val keepsLastBlock = if (endsInRow) keepsLast else !becomesText && !isBlank(text, end, last.end)
    val lastBlock = blockStore.blockStartingAt(last.start)?.takeIf { keepsLastBlock }
    val endAfter = to - edits.sumOf { it.end - it.start }
    return TableAction.Change(edits, cleared = TableLine(first.start, last.end)) { edited ->
      firstBlock?.let { blockStore.setBlock(it, first.start, first.start, edited) }
      lastBlock?.let { blockStore.setBlock(it, endAfter, endAfter, edited) }
      from
    }
  }

  fun lineBreaksAround(
    text: CharSequence,
    start: Int,
    end: Int,
  ): Pair<String, String> {
    val first = lineAt(text, start)
    val last = lineAt(text, end)
    val above = if (!isBlank(text, first.start, start) || hasRowAbove(text, first)) "\n" else ""
    val below = if (!isBlank(text, end, last.end) || hasRowBelow(text, last)) "\n" else ""
    return above to below
  }

  fun moveForward(
    text: CharSequence,
    table: TablePosition,
    endsOnEmptyRow: Boolean,
  ): TableAction {
    val row = table.row
    if (endsOnEmptyRow && table.rowIndex == table.rows.lastIndex && isEmptyRow(text, row)) return leaveEmptyRow(row)
    cellByIndex(text, row, table.cell.index + 1)?.let { return TableAction.MoveCaret(it.end) }
    table.rows.getOrNull(table.rowIndex + 1)?.let { return TableAction.MoveCaret(cellAt(text, it, it.start).end) }
    return insertRowBelow(table)
  }

  fun moveBackward(table: TablePosition): TableAction? =
    when {
      table.cell.index > 0 -> TableAction.MoveCaret(table.cell.start - 1)
      table.rowIndex > 0 -> TableAction.MoveCaret(table.rows[table.rowIndex - 1].end)
      else -> null
    }

  fun leaveCellBackward(
    text: CharSequence,
    table: TablePosition,
  ): TableAction? =
    when {
      table.cell.index > 0 || !isEmptyRow(text, table.row) -> moveBackward(table)
      table.rows.size == 1 -> leaveEmptyRow(table.row)
      table.rowIndex == 0 -> removeRowAt(text, table) { _, rows -> rows.first().start }
      else -> removeRowAt(text, table) { _, rows -> rows[table.rowIndex - 1].end }
    }

  fun insertTable(
    text: CharSequence,
    position: Int,
    rows: Int,
    columns: Int,
  ): TableAction? {
    val line = lineAt(text, position)
    if (rowBlockStartingAt(line.start) != null) return null
    val rowCount = rows.coerceIn(1, MAX_TABLE_SIZE)
    val columnCount = columns.coerceIn(1, MAX_TABLE_SIZE)
    val replacesLine = isEmptyParagraph(line) && !hasRowAbove(text, line)
    val rowText = emptyRowText(columnCount)
    val tableText = List(rowCount) { rowText }.joinToString("\n")
    val insertedText = (if (replacesLine) "" else "\n") + tableText + if (hasRowBelow(text, line)) "\n" else ""
    val first = if (replacesLine) line.start else line.end + 1
    val alignments = alignmentsForColumns("", columnCount)
    val edits = if (insertedText.isEmpty()) emptyList() else listOf(TextEdit(line.end, line.end, insertedText))
    return TableAction.Change(edits) { edited ->
      for (row in 0 until rowCount) {
        val rowStart = first + row * (rowText.length + 1)
        blockStore.setBlock(BlockType.TABLE_ROW, 0, rowStart, rowStart, edited, alignments = alignments)
      }
      first
    }
  }

  fun insertRowBelow(table: TablePosition): TableAction {
    val rowStart = table.row.end + 1
    val edit = TextEdit(table.row.end, table.row.end, "\n${emptyRowText(table.columns)}")
    return TableAction.Change(listOf(edit)) { edited ->
      blockStore.setBlock(BlockType.TABLE_ROW, 0, rowStart, rowStart, edited, alignments = table.alignments)
      rowStart
    }
  }

  fun insertColumn(
    text: CharSequence,
    table: TablePosition,
  ): TableAction {
    val column = table.cell.index
    val first = table.rows.first().start
    val edits =
      table.rows.asReversed().map { row ->
        val cell = cellByIndex(text, row, column)
        val at = cell?.end ?: row.end
        val separators = if (cell == null) column + 2 - cellCount(text, row) else 1
        TextEdit(at, at, TABLE_CELL_SEPARATOR.toString().repeat(separators))
      }
    val alignments = StringBuilder(table.alignments).insert(column + 1, TableAlignment.NONE.code).toString()
    return TableAction.Change(edits) { edited ->
      val rows = writeAlignments(edited, first, alignments)
      caretInRow(edited, rows.getOrNull(table.rowIndex), column + 1, first)
    }
  }

  fun removeRow(
    text: CharSequence,
    table: TablePosition,
  ): TableAction {
    if (table.rows.size == 1) return removeTable(table)
    return removeRowAt(text, table) { edited, rows ->
      caretInRow(edited, rows[table.rowIndex.coerceAtMost(rows.lastIndex)], table.cell.index, 0)
    }
  }

  fun removeColumn(
    text: CharSequence,
    table: TablePosition,
  ): TableAction {
    if (table.columns == 1) return removeTable(table)
    val column = table.cell.index
    val first = table.rows.first().start
    val edits =
      table.rows.asReversed().mapNotNull { row ->
        val cell = cellByIndex(text, row, column) ?: return@mapNotNull null
        val cells = cellCount(text, row)
        val from = if (cells > 1 && column == cells - 1) cell.start - 1 else cell.start
        val to = if (cells > 1 && column < cells - 1) cell.end + 1 else cell.end
        if (to > from) TextEdit(from, to, "") else null
      }
    val alignments = table.alignments.removeRange(column, column + 1)
    return TableAction.Change(edits) { edited ->
      val rows = writeAlignments(edited, first, alignments)
      caretInRow(edited, rows.getOrNull(table.rowIndex), column, first)
    }
  }

  fun setColumnAlignment(
    text: CharSequence,
    table: TablePosition,
    alignment: TableAlignment,
  ): TableAction? {
    val column = table.cell.index
    if (table.alignments[column] == alignment.code) return null
    val first = table.rows.first().start
    val alignments = table.alignments.replaceRange(column, column + 1, alignment.code.toString())
    return TableAction.Change { edited ->
      writeAlignments(edited, first, alignments)
      null
    }
  }

  private fun leaveEmptyRow(row: TableLine): TableAction {
    val edits = if (row.end > row.start) listOf(TextEdit(row.start, row.end, "")) else emptyList()
    return TableAction.Change(edits, cleared = row) { row.start }
  }

  private fun removeRowAt(
    text: CharSequence,
    table: TablePosition,
    caret: (CharSequence, List<TableLine>) -> Int,
  ): TableAction {
    val row = table.row
    val first = table.rows.first().start
    val takesLineBreakAfter = row.end < text.length
    val from = if (takesLineBreakAfter) row.start else maxOf(row.start - 1, 0)
    val to = if (takesLineBreakAfter) row.end + 1 else row.end
    val edits = if (to > from) listOf(TextEdit(from, to, "")) else emptyList()
    return TableAction.Change(edits, cleared = row) { edited ->
      val rows = tableAt(edited, first.coerceAtMost(edited.length))?.rows
      if (rows == null) from.coerceAtMost(edited.length) else caret(edited, rows)
    }
  }

  private fun removeTable(table: TablePosition): TableAction = leaveEmptyRow(TableLine(table.rows.first().start, table.rows.last().end))

  private fun writeAlignments(
    text: CharSequence,
    tableStart: Int,
    alignments: String,
  ): List<TableLine> {
    val rows = tableAt(text, tableStart.coerceAtMost(text.length))?.rows.orEmpty()
    for (row in rows) rowBlockStartingAt(row.start)?.alignments = alignments
    return rows
  }

  private fun caretInRow(
    text: CharSequence,
    row: TableLine?,
    column: Int,
    fallback: Int,
  ): Int {
    if (row == null) return fallback.coerceAtMost(text.length)
    return (cellByIndex(text, row, column) ?: lastCell(text, row)).end
  }

  private fun selectedCells(
    text: CharSequence,
    start: Int,
    end: Int,
  ): List<TableLine>? {
    if (!isTableRowAt(text, start) || end > lineAt(text, start).end) return null
    return cellRanges(text, start, end).takeIf { it.size > 1 }
  }

  private fun deletions(pieces: List<TableLine>): List<TextEdit> =
    pieces.asReversed().filter { it.length > 0 }.map { TextEdit(it.start, it.end, "") }

  private fun isEmptyParagraph(line: TableLine): Boolean = line.length == 0 && blockStore.blockStartingAt(line.start) == null

  private fun isSpareLine(
    text: CharSequence,
    line: TableLine,
  ): Boolean = isEmptyParagraph(line) && !(hasRowAbove(text, line) && hasRowBelow(text, line))

  private fun hasRowAbove(
    text: CharSequence,
    line: TableLine,
  ): Boolean = line.start > 0 && isTableRowAt(text, line.start - 1)

  private fun hasRowBelow(
    text: CharSequence,
    line: TableLine,
  ): Boolean = line.end < text.length && rowBlockStartingAt(line.end + 1) != null

  private fun rowBlockStartingAt(lineStart: Int): BlockRange? =
    blockStore.blockStartingAt(lineStart)?.takeIf { it.type == BlockType.TABLE_ROW }

  private fun lineAt(
    text: CharSequence,
    position: Int,
  ): TableLine {
    var start = position.coerceIn(0, text.length)
    while (start > 0 && text[start - 1] != '\n') start--
    var end = position.coerceIn(0, text.length)
    while (end < text.length && text[end] != '\n') end++
    return TableLine(start, end)
  }
}
