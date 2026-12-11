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
import com.swmansion.enriched.markdown.input.model.emptyRowText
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
    if (!atEdge || beside < 0 || beside > text.length) return false
    val isEmptyParagraph = line.start == line.end && blockStore.blockStartingAt(line.start) == null
    return isTableRowAt(text, beside) && !isEmptyParagraph
  }

  fun cellPieces(
    text: CharSequence,
    start: Int,
    end: Int,
  ): List<TableLine>? {
    if (end <= start || end > text.length || !isTableRowAt(text, start)) return null
    val pieces = mutableListOf<TableLine>()
    var pieceStart = start
    for (index in start until end) {
      when (text[index]) {
        '\n' -> {
          return null
        }

        TABLE_CELL_SEPARATOR -> {
          pieces.add(TableLine(pieceStart, index))
          pieceStart = index + 1
        }
      }
    }
    if (pieces.isEmpty()) return null
    pieces.add(TableLine(pieceStart, end))
    return pieces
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
    val replacesLine = line.start == line.end && blockStore.blockStartingAt(line.start) == null
    val rowText = emptyRowText(columnCount)
    val tableText = List(rowCount) { rowText }.joinToString("\n")
    val insertedText = if (replacesLine) tableText else "\n$tableText"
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

  private fun removeTable(table: TablePosition): TableAction {
    val start = table.rows.first().start
    val end = table.rows.last().end
    val edits = if (end > start) listOf(TextEdit(start, end, "")) else emptyList()
    return TableAction.Change(edits, cleared = TableLine(start, end)) { start }
  }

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
