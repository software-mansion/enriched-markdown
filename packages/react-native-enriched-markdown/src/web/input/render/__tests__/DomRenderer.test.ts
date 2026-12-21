/**
 * @jest-environment jsdom
 */
import { DomRenderer } from '../DomRenderer';
import { projectParagraphs } from '../InputProjection';
import { BlockStore } from '../../formatting/BlockStore';
import { createBlockRange as block } from '../../model/blocks';
import type { BlockType } from '../../model/blocks';
import {
  createFormattingRange as range,
  createImageRange as image,
} from '../../model/inlineStyles';

type Line = string | [BlockType, string] | [BlockType, string, number];

// Lines as plain paragraphs or [type, text, level], numbered by the real
// store so ordinals follow the same rules as in the editor.
function project(lines: readonly Line[]) {
  const text = lines.map((line) => (typeof line === 'string' ? line : line[1]));
  const ranges = [];
  let at = 0;
  for (const [i, line] of lines.entries()) {
    if (typeof line !== 'string') {
      ranges.push(block(line[0], at, at + line[1].length, line[2] ?? 0));
    }
    at += text[i]!.length + 1;
  }
  const store = new BlockStore();
  store.setRanges(ranges);
  const joined = text.join('\n');
  return projectParagraphs(joined, [], store.allRanges);
}

function render(renderer: DomRenderer, lines: readonly Line[]): void {
  renderer.render(project(lines));
}

function describeLines(root: HTMLElement): string[] {
  return [...root.children].map((line) => {
    const { block: type, depth, ordinal } = (line as HTMLElement).dataset;
    return `${type ?? 'p'}:${depth ?? '-'}:${ordinal ?? '-'}:${line.textContent}`;
  });
}

// Plain strings, not records: a failing match on records that hold DOM nodes
// runs jest's diff out of memory.
function summarize(record: MutationRecord): string {
  switch (record.type) {
    case 'characterData':
      return 'text';
    case 'attributes':
      return `attr:${record.attributeName}`;
    default:
      return `lines:+${record.addedNodes.length}-${record.removedNodes.length}`;
  }
}

const count = (mutations: string[], kind: string) =>
  mutations.filter((mutation) => mutation === kind).length;

// Renders `before`, then `after`, and returns the mutations of the second
// render next to the DOM a fresh renderer builds for `after`.
function rerender(before: readonly Line[], after: readonly Line[]) {
  const root = document.createElement('div');
  const renderer = new DomRenderer(root);
  render(renderer, before);
  const observer = new MutationObserver(() => {});
  observer.observe(root, {
    subtree: true,
    childList: true,
    characterData: true,
    attributes: true,
  });
  render(renderer, after);
  const mutations = observer.takeRecords().map(summarize);
  observer.disconnect();

  const freshRoot = document.createElement('div');
  render(new DomRenderer(freshRoot), after);
  return {
    mutations,
    lines: describeLines(root),
    expected: describeLines(freshRoot),
  };
}

const items = (type: BlockType, length: number): Line[] =>
  Array.from({ length }, (_, i): Line => [type, `item ${i}`]);

const withEmptyAt = (
  lines: Line[],
  index: number,
  type: BlockType,
  level = 0
): Line[] => [
  ...lines.slice(0, index),
  [type, '', level],
  ...lines.slice(index),
];

describe('DomRenderer list edits', () => {
  it('inserts one line for Enter in a bullet list and leaves later items alone', () => {
    const before = items('unordered-list-item', 50);
    const { mutations, lines, expected } = rerender(
      before,
      withEmptyAt(before, 1, 'unordered-list-item')
    );

    expect(lines).toEqual(expected);
    expect(mutations).toEqual(['lines:+1-0']);
  });

  it('renumbers later ordered items without rewriting their text', () => {
    const before = items('ordered-list-item', 50);
    const { mutations, lines, expected } = rerender(
      before,
      withEmptyAt(before, 1, 'ordered-list-item')
    );

    expect(lines).toEqual(expected);
    expect(count(mutations, 'lines:+1-0')).toBe(1);
    expect(count(mutations, 'attr:data-ordinal')).toBe(49);
    expect(mutations).toHaveLength(50);
  });

  it('continues the numbering when the paragraph between two lists goes', () => {
    const first = items('ordered-list-item', 3);
    const second = items('ordered-list-item', 3);
    const { mutations, lines, expected } = rerender(
      [...first, 'between', ...second],
      [...first, ...second]
    );

    expect(lines).toEqual(expected);
    expect(lines.map((line) => line.split(':')[2])).toEqual([
      '1',
      '2',
      '3',
      '4',
      '5',
      '6',
    ]);
    expect(count(mutations, 'text')).toBe(0);
  });

  it('renumbers a nested ordered list and keeps the ones after it', () => {
    const nested = (text: string): Line => ['ordered-list-item', text, 1];
    const before: Line[] = [
      ['unordered-list-item', 'a'],
      nested('x'),
      nested('y'),
      nested('z'),
      ['unordered-list-item', 'b'],
      nested('u'),
      nested('v'),
      ['ordered-list-item', 'top'],
      ['ordered-list-item', 'top'],
    ];
    const { mutations, lines, expected } = rerender(
      before,
      withEmptyAt(before, 2, 'ordered-list-item', 1)
    );

    expect(lines).toEqual(expected);
    expect(lines.map((line) => line.split(':')[2])).toEqual([
      '-',
      '1',
      '2',
      '3',
      '4',
      '-',
      '1',
      '2',
      '1',
      '2',
    ]);
    expect(mutations).toEqual([
      'lines:+1-0',
      'attr:data-ordinal',
      'attr:data-ordinal',
    ]);
  });

  it('renumbers top-level items after a nested list the edit runs into', () => {
    // Toggling the bullet into an ordered item joins it to the list below,
    // so the walk has to cross the nested items to reach them.
    const before: Line[] = [
      ['unordered-list-item', 'a'],
      ['ordered-list-item', 'x', 1],
      ['ordered-list-item', 'b'],
      ['ordered-list-item', 'c'],
    ];
    const after: Line[] = [['ordered-list-item', 'a'], ...before.slice(1)];
    const { lines, expected } = rerender(before, after);

    expect(lines).toEqual(expected);
    expect(lines.map((line) => line.split(':')[2])).toEqual([
      '1',
      '1',
      '2',
      '3',
    ]);
  });
});

describe('DomRenderer inserts', () => {
  it('attaches the lines of a first render in one insert', () => {
    const root = document.createElement('div');
    const observer = new MutationObserver(() => {});
    observer.observe(root, { childList: true });
    render(new DomRenderer(root), items('ordered-list-item', 30));
    const mutations = observer.takeRecords().map(summarize);
    observer.disconnect();

    expect(mutations).toEqual(['lines:+30-0']);
    expect(describeLines(root)[29]).toBe('ordered-list-item:0:30:item 29');
  });

  it('attaches lines pasted mid-document in one insert, in order', () => {
    const before = items('unordered-list-item', 10);
    const pasted: Line[] = ['one', 'two', 'three'];
    const after = [...before.slice(0, 5), ...pasted, ...before.slice(5)];
    const { mutations, lines, expected } = rerender(before, after);

    expect(lines).toEqual(expected);
    expect(mutations).toEqual(['lines:+3-0']);
  });
});

describe('DomRenderer admonitions', () => {
  const kinds = (root: HTMLElement) =>
    [...root.children].map((line) => {
      const { block: type, admonition } = (line as HTMLElement).dataset;
      return `${type ?? 'p'}:${admonition ?? '-'}`;
    });

  it('marks each admonition line with its type and follows a type change', () => {
    const root = document.createElement('div');
    const renderer = new DomRenderer(root);

    render(renderer, [['admonition', 'a', 0], ['admonition', 'b', 3], 'c']);
    expect(kinds(root)).toEqual([
      'admonition:note',
      'admonition:warning',
      'p:-',
    ]);
    const first = root.firstElementChild;

    render(renderer, [['admonition', 'a', 4], ['blockquote', 'b'], 'c']);
    expect(kinds(root)).toEqual(['admonition:caution', 'blockquote:-', 'p:-']);
    expect(root.firstElementChild).toBe(first);
  });
});

describe('DomRenderer direction', () => {
  it('lets every line resolve its own direction, as native does', () => {
    const root = document.createElement('div');
    const renderer = new DomRenderer(root);
    render(renderer, ['English', 'عربي', ['unordered-list-item', 'بند']]);
    render(renderer, [
      'English',
      'عربي',
      'new',
      ['unordered-list-item', 'بند'],
      '123',
    ]);
    // A line with no letters inherits; Chromium would resolve `auto` to LTR.
    expect([...root.children].map((line) => line.getAttribute('dir'))).toEqual([
      'auto',
      'auto',
      'auto',
      'auto',
      '',
    ]);
  });

  it('drops a line back to inheriting when it loses its last letter', () => {
    const root = document.createElement('div');
    const renderer = new DomRenderer(root);
    render(renderer, ['', ['unordered-list-item', '']]);
    expect(dirs(root)).toEqual(['', '']);
    render(renderer, ['عربي', ['unordered-list-item', 'بند']]);
    expect(dirs(root)).toEqual(['auto', 'auto']);
    render(renderer, ['12', ['unordered-list-item', '']]);
    expect(dirs(root)).toEqual(['', '']);
  });
});

function dirs(root: HTMLElement): (string | null)[] {
  return [...root.children].map((line) => line.getAttribute('dir'));
}

describe('DomRenderer table rows', () => {
  const row = (start: number, end: number, alignments?: string) =>
    block('table-row', start, end, 0, alignments);

  function mountRenderer() {
    const root = document.createElement('div');
    document.body.appendChild(root);
    return { root, renderer: new DomRenderer(root) };
  }

  function parts(line: Element): string[] {
    return [...line.children].map(
      (part) => `${part.className}:${part.textContent}`
    );
  }

  it('draws each cell as an element with the tab between two hidden away', () => {
    const { root, renderer } = mountRenderer();
    renderer.render(projectParagraphs('a\t\tc', [], [row(0, 4, 'l-r')]));

    const line = root.firstElementChild as HTMLElement;
    expect(line.dataset.block).toBe('table-row');
    expect(line.textContent).toBe('a\t\tc');
    expect(parts(line)).toEqual([
      'enrm-cell:a',
      'enrm-cell-separator:\t',
      'enrm-cell:',
      'enrm-cell-separator:\t',
      'enrm-cell:c',
    ]);
    expect(line.children[2]!.firstChild!.nodeName).toBe('BR');
    expect(
      [0, 2, 4].map((at) => (line.children[at] as HTMLElement).dataset.align)
    ).toEqual(['l', undefined, 'r']);
  });

  it('cuts a style run at the cell it crosses', () => {
    const { root, renderer } = mountRenderer();
    renderer.render(
      projectParagraphs('ab\tcd', [range('strong', 1, 4)], [row(0, 5)])
    );

    const [first, , second] = root.firstElementChild!.children;
    expect(
      [...first!.children].map((run) => `${run.className}:${run.textContent}`)
    ).toEqual([':a', 'enrm-strong:b']);
    expect(
      [...second!.children].map((run) => `${run.className}:${run.textContent}`)
    ).toEqual(['enrm-strong:c', ':d']);
  });

  it('keeps the cell elements when the text of one changes', () => {
    const { root, renderer } = mountRenderer();
    renderer.render(projectParagraphs('a\tb', [], [row(0, 3)]));
    const before = [...root.firstElementChild!.children];

    renderer.render(projectParagraphs('ax\tb', [], [row(0, 4)]));

    const after = [...root.firstElementChild!.children];
    expect(after).toHaveLength(before.length);
    expect(after.every((part, index) => part === before[index])).toBe(true);
    expect(parts(root.firstElementChild!)).toEqual([
      'enrm-cell:ax',
      'enrm-cell-separator:\t',
      'enrm-cell:b',
    ]);
  });

  it('ends a short row with fillers up to the columns of its table', () => {
    const { root, renderer } = mountRenderer();
    renderer.render(
      projectParagraphs('a\tb\tc\nd', [], [row(0, 5), row(6, 7)])
    );

    const short = root.children[1]!;
    expect(parts(short)).toEqual([
      'enrm-cell:d',
      'enrm-cell-filler:',
      'enrm-cell-filler:',
    ]);
    expect(short.textContent).toBe('d');
    expect((short.children[1] as HTMLElement).contentEditable).toBe('false');
  });

  it('breaks inside words only for a long word or a table that is too wide', () => {
    const { root, renderer } = mountRenderer();
    let width = 400;
    Object.defineProperty(root, 'clientWidth', { get: () => 300 });
    Object.defineProperty(root, 'scrollWidth', { get: () => width });
    const isTight = () => root.hasAttribute('data-tight-tables');
    const long = 'x'.repeat(21);

    renderer.render(projectParagraphs('wide', [], []));
    expect(isTight()).toBe(false);

    renderer.render(projectParagraphs(`a\t${long}`, [], [row(0, 23)]));
    expect(isTight()).toBe(true);
    const [first, , second] = root.firstElementChild!.children;
    expect((first as HTMLElement).dataset.longWord).toBeUndefined();
    expect((second as HTMLElement).dataset.longWord).toBe('');

    width = 300;
    renderer.fitTables();
    expect(isTight()).toBe(false);

    width = 400;
    renderer.fitTables();
    renderer.render(projectParagraphs('wide', [], []));
    expect(isTight()).toBe(false);
  });

  it('fits the tables again only when a row or the width changes', () => {
    const { root, renderer } = mountRenderer();
    let width = 300;
    const measure = jest.fn(() => 400);
    Object.defineProperty(root, 'clientWidth', { get: () => width });
    Object.defineProperty(root, 'scrollWidth', { get: measure });
    const show = (text: string, rowStart: number) =>
      renderer.render(
        projectParagraphs(text, [], [row(rowStart, text.length)])
      );

    show('x\na\tb', 2);
    expect(measure).toHaveBeenCalledTimes(1);

    show('xy\na\tb', 3);
    show('x\ny\na\tb', 4);
    renderer.fitTablesToWidth();
    expect(measure).toHaveBeenCalledTimes(1);
    expect(root.hasAttribute('data-tight-tables')).toBe(true);

    width = 200;
    renderer.fitTablesToWidth();
    expect(measure).toHaveBeenCalledTimes(2);

    show('x\ny\na\tbc', 4);
    expect(measure).toHaveBeenCalledTimes(3);
  });

  it('turns a row into a paragraph and back', () => {
    const { root, renderer } = mountRenderer();
    renderer.render(projectParagraphs('a\tb', [], [row(0, 3)]));

    renderer.render(projectParagraphs('a\tb', [], []));

    const line = root.firstElementChild as HTMLElement;
    expect(line.dataset.block).toBeUndefined();
    expect(line.textContent).toBe('a\tb');
    expect(line.querySelector('.enrm-cell')).toBeNull();

    renderer.render(projectParagraphs('a\tb', [], [row(0, 3)]));

    expect(parts(root.firstElementChild!)).toEqual([
      'enrm-cell:a',
      'enrm-cell-separator:\t',
      'enrm-cell:b',
    ]);
  });

  it('rebuilds a row something else wrote into', () => {
    const { root, renderer } = mountRenderer();
    renderer.render(projectParagraphs('a\tb', [], [row(0, 3)]));
    const line = root.firstElementChild!;
    line.insertBefore(document.createTextNode('x'), line.firstChild);
    renderer.markLinesDirty(0, 0);

    renderer.render(projectParagraphs('a\tb', [], [row(0, 3)]));

    expect(line.textContent).toBe('a\tb');
    expect(parts(line)).toEqual([
      'enrm-cell:a',
      'enrm-cell-separator:\t',
      'enrm-cell:b',
    ]);
  });
});

describe('DomRenderer images', () => {
  function mountRenderer() {
    const root = document.createElement('div');
    document.body.appendChild(root);
    return { root, renderer: new DomRenderer(root) };
  }

  it('draws an image run as an img with its url and alt', () => {
    const { root, renderer } = mountRenderer();
    renderer.render(projectParagraphs('a\uFFFCb', [image(1, 'u', 'cat')], []));

    const line = root.firstElementChild!;
    expect([...line.children].map((run) => run.nodeName)).toEqual([
      'SPAN',
      'IMG',
      'SPAN',
    ]);
    const drawn = line.children[1] as HTMLImageElement;
    expect(drawn.className).toBe('enrm-image');
    expect(drawn.getAttribute('src')).toBe('u');
    expect(drawn.getAttribute('alt')).toBe('cat');
    expect(drawn.draggable).toBe(false);
  });

  it('swaps a text run for an image in place and back', () => {
    const { root, renderer } = mountRenderer();
    renderer.render(projectParagraphs('ab', [], []));
    const line = root.firstElementChild!;

    renderer.render(projectParagraphs('\uFFFCb', [image(0, 'u', 'a')], []));
    expect(root.firstElementChild).toBe(line);
    expect([...line.children].map((run) => run.nodeName)).toEqual([
      'IMG',
      'SPAN',
    ]);

    renderer.render(projectParagraphs('ab', [], []));
    expect([...line.children].map((run) => run.nodeName)).toEqual(['SPAN']);
    expect(line.textContent).toBe('ab');
  });

  it('gives an image it already drew a new url without replacing it', () => {
    const { root, renderer } = mountRenderer();
    renderer.render(projectParagraphs('\uFFFC', [image(0, 'u', 'a')], []));
    const drawn = root.querySelector('img')!;

    renderer.render(projectParagraphs('\uFFFC', [image(0, 'v', 'b')], []));

    expect(root.querySelector('img')).toBe(drawn);
    expect(drawn.getAttribute('src')).toBe('v');
    expect(drawn.getAttribute('alt')).toBe('b');
  });
});
