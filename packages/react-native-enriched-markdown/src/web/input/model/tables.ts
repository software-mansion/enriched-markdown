import type { TableColumnAlignment } from '../../../types/MarkdownTextInputInstance';
import type { RangeBounds } from './rangeBounds';

// Between the cells of a table row, as in the core (`kTableCellSeparator`).
export const TABLE_CELL_SEPARATOR = '\t';

const SEPARATOR_CODE = 9;

export type TableAlignment = TableColumnAlignment;

const ALIGNMENT_CODES: Record<TableAlignment, string> = {
  left: 'l',
  center: 'c',
  right: 'r',
  none: '-',
};

export function alignmentCode(alignment: TableAlignment): string {
  return ALIGNMENT_CODES[alignment] ?? ALIGNMENT_CODES.none;
}

export function alignmentFromCode(code: string | undefined): TableAlignment {
  switch (code) {
    case 'l':
      return 'left';
    case 'c':
      return 'center';
    case 'r':
      return 'right';
    default:
      return 'none';
  }
}

// One character per column, whatever the stored string had.
export function alignmentsForColumns(
  alignments: string | undefined,
  columns: number
): string {
  return (alignments ?? '')
    .slice(0, columns)
    .padEnd(columns, ALIGNMENT_CODES.none);
}

export function cellCount(text: string, start = 0, end = text.length): number {
  let count = 1;
  for (let index = start; index < end; index++) {
    if (text.charCodeAt(index) === SEPARATOR_CODE) {
      count++;
    }
  }
  return count;
}

export interface TableCell extends RangeBounds {
  index: number;
}

// The cell of `line` holding `position`; a position on a separator belongs to
// the cell the separator ends.
export function cellAt(
  text: string,
  line: RangeBounds,
  position: number
): TableCell {
  let index = 0;
  let start = line.start;
  for (let at = line.start; at < line.end; at++) {
    if (text.charCodeAt(at) !== SEPARATOR_CODE) {
      continue;
    }
    if (at >= position) {
      return { index, start, end: at };
    }
    index++;
    start = at + 1;
  }
  return { index, start, end: line.end };
}

// Null when the row has no cell `index`.
export function cellByIndex(
  text: string,
  line: RangeBounds,
  index: number
): TableCell | null {
  let current = 0;
  let start = line.start;
  for (let at = line.start; at < line.end; at++) {
    if (text.charCodeAt(at) !== SEPARATOR_CODE) {
      continue;
    }
    if (current === index) {
      return { index, start, end: at };
    }
    current++;
    start = at + 1;
  }
  return current === index ? { index, start, end: line.end } : null;
}

export function lastCell(text: string, line: RangeBounds): TableCell {
  return cellAt(text, line, line.end);
}

// Whether every cell of the row is empty.
export function isEmptyRow(text: string, line: RangeBounds): boolean {
  for (let at = line.start; at < line.end; at++) {
    if (text.charCodeAt(at) !== SEPARATOR_CODE) {
      return false;
    }
  }
  return true;
}

export function emptyRowText(columns: number): string {
  return TABLE_CELL_SEPARATOR.repeat(Math.max(columns, 1) - 1);
}

// Text typed or pasted into a cell stays in it.
export function withoutCellBreaks(text: string): string {
  return text.replace(/[\t\n\r\u2028\u2029]/g, ' ');
}
