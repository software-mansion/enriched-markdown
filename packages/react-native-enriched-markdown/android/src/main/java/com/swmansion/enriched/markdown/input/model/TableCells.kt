package com.swmansion.enriched.markdown.input.model

import com.swmansion.enriched.markdown.input.editing.ZWSP
import com.swmansion.enriched.markdown.input.editing.isLineBreak

internal const val TABLE_CELL_SEPARATOR = '\t'
internal const val MAX_TABLE_SIZE = 64

enum class TableAlignment(
  val code: Char,
  val jsName: String,
) {
  LEFT('l', "left"),
  CENTER('c', "center"),
  RIGHT('r', "right"),
  NONE('-', "none"),
  ;

  companion object {
    fun fromCode(code: Char?): TableAlignment = entries.firstOrNull { it.code == code } ?: NONE

    fun fromName(name: String?): TableAlignment = entries.firstOrNull { it.jsName == name } ?: NONE
  }
}

class TableLine(
  val start: Int,
  val end: Int,
) {
  val length: Int get() = end - start
}

class TableCell(
  val index: Int,
  val start: Int,
  val end: Int,
)

internal fun alignmentsForColumns(
  alignments: String,
  columns: Int,
): String = alignments.take(columns).padEnd(columns, TableAlignment.NONE.code)

internal fun cellCount(
  text: CharSequence,
  line: TableLine,
): Int = 1 + (line.start until line.end).count { text[it] == TABLE_CELL_SEPARATOR }

internal fun cellRanges(
  text: CharSequence,
  start: Int,
  end: Int,
): List<TableLine> {
  val cells = mutableListOf<TableLine>()
  var cellStart = start
  for (index in start until end) {
    if (text[index] != TABLE_CELL_SEPARATOR) continue
    cells.add(TableLine(cellStart, index))
    cellStart = index + 1
  }
  cells.add(TableLine(cellStart, end))
  return cells
}

internal fun cellAt(
  text: CharSequence,
  line: TableLine,
  position: Int,
): TableCell {
  var index = 0
  var start = line.start
  for (at in line.start until line.end) {
    if (text[at] != TABLE_CELL_SEPARATOR) continue
    if (at >= position) return TableCell(index, start, at)
    index++
    start = at + 1
  }
  return TableCell(index, start, line.end)
}

internal fun cellByIndex(
  text: CharSequence,
  line: TableLine,
  index: Int,
): TableCell? {
  var current = 0
  var start = line.start
  for (at in line.start until line.end) {
    if (text[at] != TABLE_CELL_SEPARATOR) continue
    if (current == index) return TableCell(index, start, at)
    current++
    start = at + 1
  }
  return if (current == index) TableCell(index, start, line.end) else null
}

internal fun lastCell(
  text: CharSequence,
  line: TableLine,
): TableCell = cellAt(text, line, line.end)

internal fun isEmptyRow(
  text: CharSequence,
  line: TableLine,
): Boolean = (line.start until line.end).all { text[it] == TABLE_CELL_SEPARATOR || text[it] == ZWSP }

internal fun isAtCellStart(
  text: CharSequence,
  cell: TableCell,
  position: Int,
): Boolean = isBlank(text, cell.start, position)

internal fun isAtCellEnd(
  text: CharSequence,
  cell: TableCell,
  position: Int,
): Boolean = isBlank(text, position, cell.end)

internal fun isBlank(
  text: CharSequence,
  start: Int,
  end: Int,
): Boolean = (start until end).all { text[it] == ZWSP }

internal fun emptyRowText(columns: Int): String = TABLE_CELL_SEPARATOR.toString().repeat(maxOf(columns, 1) - 1)

internal fun withoutCellBreaks(text: String): String {
  if (text.none { it.breaksCell() }) return text
  return buildString(text.length) { for (char in text) append(if (char.breaksCell()) ' ' else char) }
}

internal fun Char.breaksCell(): Boolean = this == TABLE_CELL_SEPARATOR || isLineBreak()
