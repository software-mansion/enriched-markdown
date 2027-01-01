/**
 * @jest-environment jsdom
 */
import {
  lastState,
  mount,
  pasteText,
  pressKey,
  pressTab,
  sendClipboard,
  sendInput,
  typeText,
  type MountedHost,
} from './inputHostKit';

afterEach(() => {
  document.body.replaceChildren();
});

const TABLE = '| a | b |\n| --- | --- |\n| c | d |';

async function mountWith(markdown: string): Promise<MountedHost> {
  const mounted = mount();
  await mounted.host.setValue(markdown);
  mounted.root.focus();
  return mounted;
}

function caret({ host }: MountedHost, offset: number): void {
  host.setSelection(offset, offset);
}

function select({ host }: MountedHost, start: number, end: number): void {
  host.setSelection(start, end);
}

function rowCells(root: HTMLElement, row: number): string[] {
  return [...root.children[row]!.querySelectorAll('.enrm-cell')].map(
    (cell) => cell.textContent ?? ''
  );
}

function grid(root: HTMLElement): string[][] {
  return [...root.children]
    .filter((line) => (line as HTMLElement).dataset.block === 'table-row')
    .map((_line, row) => rowCells(root, row));
}

function caretOffset({ selections }: MountedHost): number {
  const selection = selections.at(-1)!;
  expect(selection.start).toBe(selection.end);
  return selection.start;
}

describe('a table in the input', () => {
  it('imports rows as lines with a tab between the cells', async () => {
    const { host, root } = await mountWith(TABLE);

    expect(host.value).toBe('a\tb\nc\td');
    expect(grid(root)).toEqual([
      ['a', 'b'],
      ['c', 'd'],
    ]);
    expect(host.getMarkdown()).toBe(TABLE);
  });

  it('keeps the line text in the DOM, with the tabs out of sight', async () => {
    const { root } = await mountWith(TABLE);
    const row = root.children[0] as HTMLElement;

    expect(row.textContent).toBe('a\tb');
    expect(
      [...row.children].map((child) => (child as HTMLElement).className)
    ).toEqual(['enrm-cell', 'enrm-cell-separator', 'enrm-cell']);
  });

  it('marks the cells of an aligned column', async () => {
    const { root, host } = await mountWith(
      '| a | b | c |\n| :-- | :-: | --: |\n| d | e | f |'
    );

    for (const row of [0, 1]) {
      expect(
        [...root.children[row]!.querySelectorAll('.enrm-cell')].map(
          (cell) => (cell as HTMLElement).dataset.align
        )
      ).toEqual(['l', 'c', 'r']);
    }
    expect(host.getMarkdown()).toBe(
      '| a | b | c |\n| :-- | :-: | --: |\n| d | e | f |'
    );
  });

  it('reports the cell with the caret', async () => {
    const mounted = await mountWith('| a | b |\n| --- | --: |\n| c | d |');

    caret(mounted, 7);

    expect(lastState(mounted.states).table).toEqual({
      isActive: true,
      row: 1,
      column: 1,
      alignment: 'right',
    });

    caret(mounted, 0);

    expect(lastState(mounted.states).table).toEqual({
      isActive: true,
      row: 0,
      column: 0,
      alignment: 'none',
    });
  });

  it('reports no table on any other line', async () => {
    const mounted = await mountWith(`text\n\n${TABLE}`);

    caret(mounted, 1);

    expect(lastState(mounted.states).table).toEqual({
      isActive: false,
      row: 0,
      column: 0,
      alignment: 'none',
    });
  });

  it('puts the caret of an empty cell inside that cell', async () => {
    const mounted = await mountWith('| a |  |\n| --- | --- |\n| c | d |');

    caret(mounted, 2);

    const selection = document.getSelection()!;
    const cell = mounted.root.children[0]!.querySelectorAll('.enrm-cell')[1]!;
    expect(selection.anchorNode).toBe(cell);
    expect(selection.anchorOffset).toBe(0);
  });

  it('puts a caret at the end of a cell before the tab, not after it', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 1);

    const selection = document.getSelection()!;
    expect(selection.anchorNode?.parentElement?.closest('.enrm-cell')).toBe(
      mounted.root.children[0]!.querySelector('.enrm-cell')
    );
    expect(selection.anchorOffset).toBe(1);
  });
});

describe('typing in a table', () => {
  it('types into the cell with the caret', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 1);
    typeText(mounted.root, 'x');

    expect(mounted.host.value).toBe('ax\tb\nc\td');
    expect(grid(mounted.root)[0]).toEqual(['ax', 'b']);
  });

  it('types into an empty cell', async () => {
    const mounted = await mountWith('| a |  |\n| --- | --- |\n| c | d |');

    caret(mounted, 2);
    typeText(mounted.root, 'x');

    expect(grid(mounted.root)[0]).toEqual(['a', 'x']);
    expect(mounted.host.getMarkdown()).toBe(
      '| a | x |\n| --- | --- |\n| c | d |'
    );
  });

  it.each(['\n', '\t', '\u2028', '\u2029'])(
    'turns %j in inserted text into a space',
    async (separator) => {
      const mounted = await mountWith(TABLE);

      caret(mounted, 1);
      await pasteText(mounted.root, `x${separator}y`);

      expect(mounted.host.value).toBe('ax y\tb\nc\td');
      expect(grid(mounted.root)).toEqual([
        ['ax y', 'b'],
        ['c', 'd'],
      ]);
    }
  );

  it('keeps the styles of text pasted into a cell and drops its blocks', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 1);
    await pasteText(mounted.root, '# **x**');

    expect(mounted.host.getMarkdown()).toBe(
      '| a**x** | b |\n| --- | --- |\n| c | d |'
    );
  });

  it('escapes a typed pipe', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 1);
    typeText(mounted.root, '|');

    expect(mounted.host.getMarkdown()).toBe(
      '| a\\| | b |\n| --- | --- |\n| c | d |'
    );
  });
});

describe('Return and Tab in a table', () => {
  it('moves to the end of the next cell on Return', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 0);
    sendInput(mounted.root, 'insertParagraph');

    expect(mounted.host.value).toBe('a\tb\nc\td');
    expect(caretOffset(mounted)).toBe(3);
  });

  it('moves from the last cell of a row to the first of the next', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 3);
    sendInput(mounted.root, 'insertParagraph');

    expect(caretOffset(mounted)).toBe(5);
  });

  it('adds a row on Return in the last cell', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 7);
    sendInput(mounted.root, 'insertParagraph');

    expect(mounted.host.value).toBe('a\tb\nc\td\n\t');
    expect(caretOffset(mounted)).toBe(8);
    expect(grid(mounted.root)).toEqual([
      ['a', 'b'],
      ['c', 'd'],
      ['', ''],
    ]);
  });

  it('ends the table on Return in a last row with nothing in it', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 7);
    sendInput(mounted.root, 'insertParagraph');
    sendInput(mounted.root, 'insertParagraph');

    expect(mounted.host.value).toBe('a\tb\nc\td\n');
    expect(caretOffset(mounted)).toBe(8);
    expect(lastState(mounted.states).table.isActive).toBe(false);
    typeText(mounted.root, 'x');
    expect(mounted.host.getMarkdown()).toBe(`${TABLE}\n\nx`);
  });

  it('walks through an empty row that is not the last one', async () => {
    const mounted = await mountWith(
      '| a | b |\n| --- | --- |\n|  |  |\n| c | d |'
    );

    caret(mounted, 4);
    sendInput(mounted.root, 'insertParagraph');
    expect(caretOffset(mounted)).toBe(5);
    sendInput(mounted.root, 'insertParagraph');
    expect(caretOffset(mounted)).toBe(7);

    expect(mounted.host.value).toBe('a\tb\n\t\nc\td');
  });

  it('moves between cells on Tab and Shift+Tab', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 0);
    expect(pressTab(mounted.root).defaultPrevented).toBe(true);
    expect(caretOffset(mounted)).toBe(3);
    pressTab(mounted.root);
    expect(caretOffset(mounted)).toBe(5);
    expect(pressTab(mounted.root, true).defaultPrevented).toBe(true);
    expect(caretOffset(mounted)).toBe(3);
    pressTab(mounted.root, true);
    expect(caretOffset(mounted)).toBe(1);
    expect(mounted.host.value).toBe('a\tb\nc\td');
  });

  it('leaves Shift+Tab in the first cell to the browser', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 1);

    expect(pressTab(mounted.root, true).defaultPrevented).toBe(false);
  });

  it('adds a row on Tab in the last cell, even from an empty row', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 7);
    pressTab(mounted.root);
    pressTab(mounted.root);
    pressTab(mounted.root);

    expect(mounted.host.value).toBe('a\tb\nc\td\n\t\n\t');
  });

  it('undoes an added row in one step', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 7);
    sendInput(mounted.root, 'insertParagraph');
    mounted.host.undo();

    expect(mounted.host.value).toBe('a\tb\nc\td');
    expect(mounted.host.getMarkdown()).toBe(TABLE);
  });
});

describe('arrow keys around a table', () => {
  const DOCUMENT = `x\n\n${TABLE}\n\ny`;
  // "x\na\tb\nc\td\ny": x 0, a 2, b 4, c 6, d 8, y 10

  it('steps over a cell edge and a row edge on Right and Left', async () => {
    const mounted = await mountWith(DOCUMENT);
    expect(mounted.host.value).toBe('x\na\tb\nc\td\ny');

    caret(mounted, 3);
    expect(pressKey(mounted.root, 'ArrowRight').defaultPrevented).toBe(true);
    expect(caretOffset(mounted)).toBe(4);
    caret(mounted, 5);
    pressKey(mounted.root, 'ArrowRight');
    expect(caretOffset(mounted)).toBe(6);
    pressKey(mounted.root, 'ArrowLeft');
    expect(caretOffset(mounted)).toBe(5);
    caret(mounted, 4);
    pressKey(mounted.root, 'ArrowLeft');
    expect(caretOffset(mounted)).toBe(3);
  });

  it('steps into a table from the lines around it', async () => {
    const mounted = await mountWith(DOCUMENT);

    caret(mounted, 10);
    expect(pressKey(mounted.root, 'ArrowLeft').defaultPrevented).toBe(true);
    expect(caretOffset(mounted)).toBe(9);
    caret(mounted, 1);
    pressKey(mounted.root, 'ArrowRight');
    expect(caretOffset(mounted)).toBe(2);
  });

  it('leaves a step inside a cell or between other lines to the browser', async () => {
    const mounted = await mountWith(`${DOCUMENT}\n\nz`);

    caret(mounted, 2);
    expect(pressKey(mounted.root, 'ArrowRight').defaultPrevented).toBe(false);
    caret(mounted, 11);
    expect(pressKey(mounted.root, 'ArrowRight').defaultPrevented).toBe(false);
    expect(pressKey(mounted.root, 'ArrowDown').defaultPrevented).toBe(false);
  });

  it('goes to the same column of the row below and above', async () => {
    const mounted = await mountWith(DOCUMENT);

    caret(mounted, 5);
    expect(pressKey(mounted.root, 'ArrowDown').defaultPrevented).toBe(true);
    expect(caretOffset(mounted)).toBe(9);
    pressKey(mounted.root, 'ArrowUp');
    expect(caretOffset(mounted)).toBe(5);
  });

  it('goes out of the table from its first and last row', async () => {
    const mounted = await mountWith(DOCUMENT);

    caret(mounted, 9);
    pressKey(mounted.root, 'ArrowDown');
    expect(caretOffset(mounted)).toBe(10);
    caret(mounted, 3);
    pressKey(mounted.root, 'ArrowUp');
    expect(caretOffset(mounted)).toBe(1);
  });

  it('goes into the table from the lines around it', async () => {
    const mounted = await mountWith(DOCUMENT);

    caret(mounted, 0);
    pressKey(mounted.root, 'ArrowDown');
    expect(caretOffset(mounted)).toBe(3);
    caret(mounted, 11);
    pressKey(mounted.root, 'ArrowUp');
    expect(caretOffset(mounted)).toBe(7);
  });

  it('extends the selection with Shift', async () => {
    const mounted = await mountWith(DOCUMENT);

    caret(mounted, 3);
    pressKey(mounted.root, 'ArrowRight', { shiftKey: true });
    expect(mounted.selections.at(-1)).toEqual({ start: 3, end: 4 });
    pressKey(mounted.root, 'ArrowDown', { shiftKey: true });
    expect(mounted.selections.at(-1)).toEqual({ start: 3, end: 9 });
  });

  it('leaves a modified arrow key to the browser', async () => {
    const mounted = await mountWith(DOCUMENT);

    caret(mounted, 3);
    expect(
      pressKey(mounted.root, 'ArrowRight', { altKey: true }).defaultPrevented
    ).toBe(false);
    expect(
      pressKey(mounted.root, 'ArrowDown', { metaKey: true }).defaultPrevented
    ).toBe(false);
  });
});

describe('deleting in a table', () => {
  it('moves to the cell before on Backspace at the start of a cell', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 2);
    sendInput(mounted.root, 'deleteContentBackward');

    expect(mounted.host.value).toBe('a\tb\nc\td');
    expect(caretOffset(mounted)).toBe(1);
  });

  it('moves to the row above on Backspace at the start of a row', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 4);
    sendInput(mounted.root, 'deleteContentBackward');

    expect(mounted.host.value).toBe('a\tb\nc\td');
    expect(caretOffset(mounted)).toBe(3);
  });

  it('does nothing on Backspace at the start of the table', async () => {
    const mounted = await mountWith(`x\n\n${TABLE}`);

    caret(mounted, 2);
    sendInput(mounted.root, 'deleteContentBackward');

    expect(mounted.host.value).toBe('x\na\tb\nc\td');
    expect(mounted.host.getMarkdown()).toBe(`x\n\n${TABLE}`);
  });

  it('removes a row with nothing in it on Backspace', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 7);
    sendInput(mounted.root, 'insertParagraph');
    sendInput(mounted.root, 'deleteContentBackward');

    expect(mounted.host.value).toBe('a\tb\nc\td');
    expect(caretOffset(mounted)).toBe(7);
    expect(mounted.host.getMarkdown()).toBe(TABLE);
  });

  it('removes an empty first row and stays at the start of the next one', async () => {
    const mounted = await mountWith('|  |  |\n| --- | --- |\n| c | d |');

    caret(mounted, 0);
    sendInput(mounted.root, 'deleteContentBackward');

    expect(mounted.host.value).toBe('c\td');
    expect(caretOffset(mounted)).toBe(0);
    expect(mounted.host.getMarkdown()).toBe('| c | d |\n| --- | --- |');
  });

  it('takes Backspace at the start of a cell on the key itself', async () => {
    const mounted = await mountWith('| a |  |\n| --- | --- |\n|  |  |');

    caret(mounted, 2);
    expect(pressKey(mounted.root, 'Backspace').defaultPrevented).toBe(true);
    expect(caretOffset(mounted)).toBe(1);
    expect(pressKey(mounted.root, 'Backspace').defaultPrevented).toBe(false);

    caret(mounted, 3);
    expect(pressKey(mounted.root, 'Backspace').defaultPrevented).toBe(true);
    expect(mounted.host.value).toBe('a\t');
    expect(caretOffset(mounted)).toBe(2);
  });

  it('takes Delete at the end of a cell on the key itself', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 1);
    expect(pressKey(mounted.root, 'Delete').defaultPrevented).toBe(true);
    caret(mounted, 0);
    expect(pressKey(mounted.root, 'Delete').defaultPrevented).toBe(false);
    expect(mounted.host.value).toBe('a\tb\nc\td');
  });

  it('keeps the text after a table out of it on Backspace', async () => {
    const mounted = await mountWith(`${TABLE}\n\nxy`);

    caret(mounted, 8);
    sendInput(mounted.root, 'deleteContentBackward');

    expect(mounted.host.value).toBe('a\tb\nc\td\nxy');
    expect(caretOffset(mounted)).toBe(7);
  });

  it('keeps a table out of the text before it on Delete', async () => {
    const mounted = await mountWith(`xy\n\n${TABLE}`);

    caret(mounted, 2);
    sendInput(mounted.root, 'deleteContentForward');

    expect(mounted.host.value).toBe('xy\na\tb\nc\td');
    expect(mounted.host.getMarkdown()).toBe(`xy\n\n${TABLE}`);
  });

  it('deletes an empty line beside a table', async () => {
    const mounted = await mountWith(`x\n\n\n${TABLE}\n\n\ny`);
    expect(mounted.host.value).toBe('x\n\na\tb\nc\td\n\ny');

    caret(mounted, 11);
    sendInput(mounted.root, 'deleteContentBackward');
    expect(mounted.host.value).toBe('x\n\na\tb\nc\td\ny');
    expect(caretOffset(mounted)).toBe(10);

    caret(mounted, 2);
    sendInput(mounted.root, 'deleteContentForward');
    expect(mounted.host.value).toBe('x\na\tb\nc\td\ny');
    expect(mounted.host.getMarkdown()).toBe(`x\n\n${TABLE}\n\ny`);
  });

  it('deletes inside a cell on Backspace', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 3);
    sendInput(mounted.root, 'deleteContentBackward');

    expect(mounted.host.value).toBe('a\t\nc\td');
  });

  it('keeps a word delete inside the cell', async () => {
    const mounted = await mountWith('| a b | c d |\n| --- | --- |');

    caret(mounted, 5);
    sendInput(mounted.root, 'deleteWordBackward');
    expect(mounted.host.value).toBe('a b\t d');

    caret(mounted, 0);
    sendInput(mounted.root, 'deleteHardLineForward');
    expect(mounted.host.value).toBe('\t d');
  });

  it('does nothing on Delete at the end of a cell', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 1);
    sendInput(mounted.root, 'deleteContentForward');
    caret(mounted, 3);
    sendInput(mounted.root, 'deleteContentForward');

    expect(mounted.host.value).toBe('a\tb\nc\td');
  });

  it('empties the selected cells of a row and keeps them apart', async () => {
    const mounted = await mountWith('| ab | cd | ef |\n| --- | --- | --- |');

    select(mounted, 1, 7);
    sendInput(mounted.root, 'deleteContentBackward');

    expect(mounted.host.value).toBe('a\t\tf');
    expect(caretOffset(mounted)).toBe(1);

    mounted.host.undo();

    expect(mounted.host.value).toBe('ab\tcd\tef');
  });

  it('types over a selection across cells into the first of them', async () => {
    const mounted = await mountWith('| ab | cd |\n| --- | --- |');

    select(mounted, 1, 4);
    typeText(mounted.root, 'x');

    expect(mounted.host.value).toBe('ax\td');
    expect(caretOffset(mounted)).toBe(2);
  });
});

describe('table commands', () => {
  it('inserts a table in place of an empty line', async () => {
    const mounted = mount();
    mounted.root.focus();

    mounted.host.insertTable(2, 3);

    expect(mounted.host.value).toBe('\t\t\n\t\t');
    expect(grid(mounted.root)).toEqual([
      ['', '', ''],
      ['', '', ''],
    ]);
    expect(caretOffset(mounted)).toBe(0);
    expect(lastState(mounted.states).table).toEqual({
      isActive: true,
      row: 0,
      column: 0,
      alignment: 'none',
    });

    mounted.host.undo();

    expect(mounted.host.value).toBe('');
    expect(grid(mounted.root)).toEqual([]);
  });

  it('inserts a table below a line with text', async () => {
    const mounted = await mountWith('text');

    caret(mounted, 2);
    mounted.host.insertTable(1, 2);
    typeText(mounted.root, 'a');

    expect(mounted.host.value).toBe('text\na\t');
    expect(mounted.host.getMarkdown()).toBe('text\n\n| a |  |\n| --- | --- |');
  });

  it('inserts a table with one cell', async () => {
    const mounted = mount();
    mounted.root.focus();

    mounted.host.insertTable(1, 1);
    typeText(mounted.root, 'a');

    expect(mounted.host.getMarkdown()).toBe('| a |\n| --- |');
  });

  it('inserts no table inside a table', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 1);
    mounted.host.insertTable(2, 2);

    expect(mounted.host.value).toBe('a\tb\nc\td');
  });

  it('adds a row below the one with the caret', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 1);
    mounted.host.insertTableRow();

    expect(mounted.host.value).toBe('a\tb\n\t\nc\td');
    expect(caretOffset(mounted)).toBe(4);
    expect(lastState(mounted.states).table.row).toBe(1);
  });

  it('adds a column after the one with the caret', async () => {
    const mounted = await mountWith('| a | b |\n| :-- | --: |\n| c | d |');

    caret(mounted, 5);
    mounted.host.insertTableColumn();

    expect(mounted.host.value).toBe('a\t\tb\nc\t\td');
    expect(caretOffset(mounted)).toBe(7);
    expect(mounted.host.getMarkdown()).toBe(
      '| a |  | b |\n| :-- | --- | --: |\n| c |  | d |'
    );

    mounted.host.undo();

    expect(mounted.host.getMarkdown()).toBe(
      '| a | b |\n| :-- | --: |\n| c | d |'
    );
  });

  it('removes the row with the caret', async () => {
    const mounted = await mountWith(`${TABLE}\n| e | f |`);

    caret(mounted, 7);
    mounted.host.removeTableRow();

    expect(mounted.host.value).toBe('a\tb\ne\tf');
    expect(caretOffset(mounted)).toBe(7);

    mounted.host.removeTableRow();

    expect(mounted.host.value).toBe('a\tb');
    expect(caretOffset(mounted)).toBe(3);
  });

  it('makes the next row the header when the header is removed', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 0);
    mounted.host.removeTableRow();

    expect(mounted.host.getMarkdown()).toBe('| c | d |\n| --- | --- |');
  });

  it('removes the table with its only row', async () => {
    const mounted = await mountWith('x\n\n| a | b |\n| --- | --- |');

    caret(mounted, 3);
    mounted.host.removeTableRow();

    expect(mounted.host.value).toBe('x\n');
    expect(lastState(mounted.states).table.isActive).toBe(false);
  });

  it('removes the last row of a document without touching the line above', async () => {
    const mounted = await mountWith(`x\n\n\n${TABLE}`);

    expect(mounted.host.value).toBe('x\n\na\tb\nc\td');
    caret(mounted, 3);
    mounted.host.removeTableRow();
    mounted.host.removeTableRow();

    expect(mounted.host.value).toBe('x\n\n');
    expect(mounted.root.querySelectorAll('[data-block]')).toHaveLength(0);
  });

  it('removes the column with the caret', async () => {
    const mounted = await mountWith(
      '| a | b | c |\n| :-- | :-: | --: |\n| d | e | f |'
    );

    caret(mounted, 3);
    mounted.host.removeTableColumn();

    expect(mounted.host.getMarkdown()).toBe(
      '| a | c |\n| :-- | --: |\n| d | f |'
    );
    expect(caretOffset(mounted)).toBe(3);

    mounted.host.removeTableColumn();

    expect(mounted.host.getMarkdown()).toBe('| a |\n| :-- |\n| d |');

    mounted.host.removeTableColumn();

    expect(mounted.host.value).toBe('');
    expect(lastState(mounted.states).table.isActive).toBe(false);
  });

  it('aligns the column with the caret on every row', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 7);
    mounted.host.setTableColumnAlignment('center');

    expect(mounted.host.getMarkdown()).toBe(
      '| a | b |\n| --- | :-: |\n| c | d |'
    );
    expect(lastState(mounted.states).table.alignment).toBe('center');
    expect(
      (mounted.root.children[0]!.children[2] as HTMLElement).dataset.align
    ).toBe('c');

    mounted.host.setTableColumnAlignment('none');

    expect(mounted.host.getMarkdown()).toBe(TABLE);

    mounted.host.undo();
    mounted.host.undo();

    expect(mounted.host.getMarkdown()).toBe(TABLE);
    expect(mounted.host.value).toBe('a\tb\nc\td');

    caret(mounted, 0);
    mounted.host.redo();

    expect(caretOffset(mounted)).toBe(7);
  });

  it('gives a new row the alignments of its table', async () => {
    const mounted = await mountWith('| a | b |\n| --- | --: |');

    caret(mounted, 3);
    sendInput(mounted.root, 'insertParagraph');
    typeText(mounted.root, 'c');

    expect(lastState(mounted.states).table).toEqual({
      isActive: true,
      row: 1,
      column: 0,
      alignment: 'none',
    });
    expect(mounted.host.getMarkdown()).toBe(
      '| a | b |\n| --- | --: |\n| c |  |'
    );
  });

  it('does nothing outside a table', async () => {
    const mounted = await mountWith('text');

    caret(mounted, 1);
    mounted.host.insertTableRow();
    mounted.host.insertTableColumn();
    mounted.host.removeTableRow();
    mounted.host.removeTableColumn();
    mounted.host.setTableColumnAlignment('left');

    expect(mounted.host.getMarkdown()).toBe('text');
    expect(mounted.histories.at(-1)?.canUndo ?? false).toBe(false);
  });

  it('leaves table rows alone when another block is toggled', async () => {
    const mounted = await mountWith(TABLE);

    caret(mounted, 1);
    mounted.host.toggleHeading(1);
    mounted.host.toggleUnorderedList();
    mounted.host.toggleBlockquote();
    mounted.host.toggleCodeBlock();
    mounted.host.toggleTaskList();
    mounted.host.indentList();

    expect(mounted.host.getMarkdown()).toBe(TABLE);
  });

  it('turns a block off again from a selection that starts in a table', async () => {
    const markdown = `${TABLE}\n\nx`;
    const mounted = await mountWith(markdown);
    const all = mounted.host.value.length;

    select(mounted, 0, all);
    mounted.host.toggleUnorderedList();
    expect(mounted.host.getMarkdown()).toBe(`${TABLE}\n\n- x`);
    select(mounted, 0, all);
    mounted.host.toggleUnorderedList();
    expect(mounted.host.getMarkdown()).toBe(markdown);

    select(mounted, 0, all);
    mounted.host.toggleBlockquote();
    expect(mounted.host.getMarkdown()).toBe(`${TABLE}\n\n> x`);
    select(mounted, 0, all);
    mounted.host.toggleBlockquote();
    expect(mounted.host.getMarkdown()).toBe(markdown);
  });

  it('styles text across cells one cell at a time', async () => {
    const mounted = await mountWith(TABLE);

    select(mounted, 0, 3);
    mounted.host.toggleBold();

    expect(mounted.host.getMarkdown()).toBe(
      '| **a** | **b** |\n| --- | --- |\n| c | d |'
    );
  });
});

describe('a separator the browser deletes', () => {
  it('puts it back in the page', async () => {
    const mounted = await mountWith(TABLE);
    caret(mounted, 1);

    mounted.root.dispatchEvent(
      new Event('compositionstart', { bubbles: true })
    );
    mounted.root.querySelector('.enrm-cell-separator')!.textContent = '';
    mounted.root.dispatchEvent(new Event('compositionend', { bubbles: true }));

    expect(mounted.host.value).toBe('a\tb\nc\td');
    expect(
      mounted.root.querySelector('.enrm-cell-separator')!.textContent
    ).toBe('\t');
  });
});

describe('copying from a table', () => {
  it('copies part of a row as its text', async () => {
    const mounted = await mountWith('| ab | cd |\n| --- | --- |');

    select(mounted, 0, 2);
    const copied = sendClipboard(mounted.root, 'copy');

    expect(copied.get('text/markdown')).toBe('ab');
  });

  it('copies whole rows as a table', async () => {
    const mounted = await mountWith(TABLE);

    select(mounted, 0, 7);
    const copied = sendClipboard(mounted.root, 'copy');

    expect(copied.get('text/markdown')).toBe(TABLE);
  });

  it('copies a partly selected row as text above the whole rows', async () => {
    const mounted = await mountWith(`${TABLE}\n| e | f |`);

    select(mounted, 2, 11);

    expect(sendClipboard(mounted.root, 'copy').get('text/markdown')).toBe(
      'b\n\n| c | d |\n| --- | --- |\n| e | f |'
    );
  });

  it('copies the empty rows of a whole table', async () => {
    const empty = '|  |\n| --- |\n| a |\n|  |';
    const mounted = await mountWith(empty);

    select(mounted, 0, 3);

    expect(sendClipboard(mounted.root, 'copy').get('text/markdown')).toBe(
      empty
    );
  });

  it('pastes a copied table as a table', async () => {
    const mounted = mount();
    mounted.root.focus();

    await pasteText(mounted.root, TABLE, 'text/markdown');

    expect(mounted.host.value).toBe('a\tb\nc\td');
    expect(mounted.host.getMarkdown()).toBe(TABLE);
  });

  it('pastes the same text with other styles and alignments over a table', async () => {
    const mounted = await mountWith(TABLE);
    const pasted = '| **a** | b |\n| :-: | --- |\n| c | d |';

    select(mounted, 0, 7);
    await pasteText(mounted.root, pasted, 'text/markdown');

    expect(mounted.host.value).toBe('a\tb\nc\td');
    expect(mounted.host.getMarkdown()).toBe(pasted);
    expect(caretOffset(mounted)).toBe(7);

    mounted.host.undo();
    expect(mounted.host.getMarkdown()).toBe(TABLE);
    mounted.host.redo();
    expect(mounted.host.getMarkdown()).toBe(pasted);
    expect(caretOffset(mounted)).toBe(7);
  });

  it('drops the styles of the replaced text after a paste over the same text', async () => {
    const mounted = await mountWith(
      '| **a** | **b** |\n| --- | --- |\n| **c** | **d** |'
    );

    select(mounted, 0, 7);
    await pasteText(mounted.root, TABLE, 'text/markdown');
    typeText(mounted.root, 'x');

    expect(mounted.host.getMarkdown()).toBe(
      '| a | b |\n| --- | --- |\n| c | dx |'
    );
  });
});
