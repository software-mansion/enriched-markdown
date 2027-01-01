import {
  alignmentCode,
  alignmentFromCode,
  alignmentsForColumns,
  cellAt,
  cellByIndex,
  cellCount,
  emptyRowText,
  isEmptyRow,
  lastCell,
  withoutCellBreaks,
} from '../tables';

// "x\nab\t\tcd"
//  row line: 2-7, cells [2,4) [5,5) [6,8)
const text = 'x\nab\t\tcd';
const row = { start: 2, end: 8 };

describe('table cells', () => {
  it('counts the cells of a row', () => {
    expect(cellCount('')).toBe(1);
    expect(cellCount('a')).toBe(1);
    expect(cellCount('\t')).toBe(2);
    expect(cellCount(text, row.start, row.end)).toBe(3);
  });

  it('finds the cell holding a position', () => {
    expect(cellAt(text, row, 2)).toEqual({ index: 0, start: 2, end: 4 });
    expect(cellAt(text, row, 3)).toEqual({ index: 0, start: 2, end: 4 });
    expect(cellAt(text, row, 5)).toEqual({ index: 1, start: 5, end: 5 });
    expect(cellAt(text, row, 6)).toEqual({ index: 2, start: 6, end: 8 });
    expect(cellAt(text, row, 8)).toEqual({ index: 2, start: 6, end: 8 });
  });

  it('gives the end of a cell to that cell, not to the next one', () => {
    expect(cellAt(text, row, 4)).toEqual({ index: 0, start: 2, end: 4 });
  });

  it('finds a cell by its index', () => {
    expect(cellByIndex(text, row, 0)).toEqual({ index: 0, start: 2, end: 4 });
    expect(cellByIndex(text, row, 1)).toEqual({ index: 1, start: 5, end: 5 });
    expect(cellByIndex(text, row, 2)).toEqual({ index: 2, start: 6, end: 8 });
    expect(cellByIndex(text, row, 3)).toBeNull();
    expect(lastCell(text, row)).toEqual({ index: 2, start: 6, end: 8 });
  });

  it('treats an empty line as one empty cell', () => {
    const line = { start: 0, end: 0 };
    expect(cellAt('', line, 0)).toEqual({ index: 0, start: 0, end: 0 });
    expect(cellByIndex('', line, 0)).toEqual({ index: 0, start: 0, end: 0 });
    expect(isEmptyRow('', line)).toBe(true);
  });

  it('tells a row of empty cells from one with text', () => {
    expect(isEmptyRow('\t\t', { start: 0, end: 2 })).toBe(true);
    expect(isEmptyRow('\t \t', { start: 0, end: 3 })).toBe(false);
    expect(isEmptyRow(text, row)).toBe(false);
  });

  it('writes an empty row for a column count', () => {
    expect(emptyRowText(1)).toBe('');
    expect(emptyRowText(3)).toBe('\t\t');
    expect(emptyRowText(0)).toBe('');
  });

  it('takes tabs and line breaks out of inserted text', () => {
    expect(withoutCellBreaks('a\tb\nc')).toBe('a b c');
  });
});

describe('table alignments', () => {
  it('maps alignments to their codes and back', () => {
    for (const alignment of ['left', 'center', 'right', 'none'] as const) {
      expect(alignmentFromCode(alignmentCode(alignment))).toBe(alignment);
    }
    expect(alignmentFromCode(undefined)).toBe('none');
    expect(alignmentFromCode('x')).toBe('none');
  });

  it('fits stored alignments to a column count', () => {
    expect(alignmentsForColumns(undefined, 2)).toBe('--');
    expect(alignmentsForColumns('lc', 3)).toBe('lc-');
    expect(alignmentsForColumns('lcr', 2)).toBe('lc');
  });
});
