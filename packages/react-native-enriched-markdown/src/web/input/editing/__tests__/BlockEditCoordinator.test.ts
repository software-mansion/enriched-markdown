import { BlockEditCoordinator } from '../BlockEditCoordinator';
import { BlockStore } from '../../formatting/BlockStore';
import { createBlockRange as block, MAX_LIST_DEPTH } from '../../model/blocks';

// "stack\nreview\nmerge": 0-5 | 6-12 | 13-18
const text = 'stack\nreview\nmerge';

function caret(position: number) {
  return { start: position, end: position };
}

function depths(store: BlockStore) {
  return store.allRanges.map((b) => [b.type, b.level]);
}

describe('BlockEditCoordinator', () => {
  it('indents no deeper than one level below the item above', () => {
    const store = new BlockStore();
    store.setRanges([
      block('unordered-list-item', 0, 5),
      block('unordered-list-item', 6, 12),
    ]);
    const coordinator = new BlockEditCoordinator(store);

    expect(coordinator.changeListDepthBy(1, caret(8), text)).toBe(true);
    // The ancestry clamp holds it at 1, so the second press changes nothing.
    expect(coordinator.changeListDepthBy(1, caret(8), text)).toBe(false);

    expect(depths(store)).toEqual([
      ['unordered-list-item', 0],
      ['unordered-list-item', 1],
    ]);
  });

  // The first item has nothing to nest under, so this never leaves depth 0.
  it('reports no change when indenting the first item of a list', () => {
    const store = new BlockStore();
    store.setRanges([block('unordered-list-item', 0, 5)]);
    const coordinator = new BlockEditCoordinator(store);

    expect(coordinator.changeListDepthBy(1, caret(2), text)).toBe(false);

    expect(depths(store)).toEqual([['unordered-list-item', 0]]);
  });

  it('outdents at depth 0 out of the list, and indent starts a list only on a paragraph', () => {
    const store = new BlockStore();
    store.setRanges([
      block('unordered-list-item', 0, 5),
      block('h2', 13, 18, 2),
    ]);
    const coordinator = new BlockEditCoordinator(store);

    expect(coordinator.changeListDepthBy(-1, caret(2), text)).toBe(true);
    expect(coordinator.changeListDepthBy(1, caret(8), text)).toBe(true);
    expect(coordinator.changeListDepthBy(1, caret(15), text)).toBe(false);

    expect(depths(store)).toEqual([
      ['unordered-list-item', 0],
      ['h2', 2],
    ]);
  });

  it('changes depth only on the list items a selection touches', () => {
    const store = new BlockStore();
    store.setRanges([
      block('unordered-list-item', 0, 5),
      block('unordered-list-item', 6, 12),
    ]);
    const coordinator = new BlockEditCoordinator(store);

    // Selection spans "review" (item) and "merge" (paragraph).
    coordinator.changeListDepthBy(1, { start: 8, end: 15 }, text);

    expect(depths(store)).toEqual([
      ['unordered-list-item', 0],
      ['unordered-list-item', 1],
    ]);
  });

  it('toggles the type across a selection and switching type keeps depth', () => {
    const store = new BlockStore();
    store.setRanges([
      block('unordered-list-item', 0, 5),
      block('unordered-list-item', 6, 12, 1),
    ]);
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleListType(
      'ordered-list-item',
      { start: 0, end: 18 },
      text
    );
    expect(depths(store)).toEqual([
      ['ordered-list-item', 0],
      ['ordered-list-item', 1],
      ['ordered-list-item', 0],
    ]);

    coordinator.toggleListType(
      'ordered-list-item',
      { start: 0, end: 12 },
      text
    );
    expect(depths(store)).toEqual([['ordered-list-item', 0]]);
  });

  it('toggles a list over an empty line as an anchor, and back off', () => {
    // "a\n\nb": 0-1 | 2 (empty) | 3-4, with a heading after the selection.
    const gapped = 'a\n\nb\nc';
    const store = new BlockStore();
    store.setRanges([block('h1', 5, 6, 1)]);
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleListType(
      'unordered-list-item',
      { start: 0, end: 4 },
      gapped
    );
    expect(store.allRanges.map((b) => [b.type, b.start, b.end])).toEqual([
      ['unordered-list-item', 0, 1],
      ['unordered-list-item', 2, 2],
      ['unordered-list-item', 3, 4],
      ['h1', 5, 6],
    ]);

    coordinator.toggleListType(
      'unordered-list-item',
      { start: 0, end: 4 },
      gapped
    );
    expect(depths(store)).toEqual([['h1', 1]]);
  });

  it('clears an empty last list item when the selection reaches the end', () => {
    const store = new BlockStore();
    store.setRanges([
      block('unordered-list-item', 0, 1),
      block('unordered-list-item', 2, 3),
      block('unordered-list-item', 4, 4),
    ]);
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleListType(
      'unordered-list-item',
      { start: 0, end: 4 },
      'a\nb\n'
    );

    expect(store.allRanges).toEqual([]);
  });

  it('lists an empty last line too when the selection reaches the end', () => {
    const store = new BlockStore();
    store.setRanges([block('blockquote', 0, 1), block('blockquote', 2, 3)]);
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleListType(
      'ordered-list-item',
      { start: 0, end: 4 },
      'a\nb\n'
    );

    expect(store.allRanges.map((b) => [b.type, b.start, b.end])).toEqual([
      ['ordered-list-item', 0, 1],
      ['ordered-list-item', 2, 3],
      ['ordered-list-item', 4, 4],
    ]);
  });

  it('stops indenting at MAX_LIST_DEPTH', () => {
    // A ladder of items each one level deeper, so the last already sits at
    // the cap and the ancestry clamp is not what holds it there.
    const count = MAX_LIST_DEPTH + 1;
    const ladder = Array.from({ length: count }, () => 'item').join('\n');
    const store = new BlockStore();
    store.setRanges(
      Array.from({ length: count }, (_, i) =>
        block('unordered-list-item', i * 5, i * 5 + 4, i)
      )
    );
    const coordinator = new BlockEditCoordinator(store);

    expect(
      coordinator.changeListDepthBy(1, caret((count - 1) * 5 + 2), ladder)
    ).toBe(false);

    expect(store.allRanges.map((b) => b.level)).toEqual(
      Array.from({ length: count }, (_, i) => i)
    );
  });

  describe('toggleHeading', () => {
    it('applies the level to every line the selection touches', () => {
      const store = new BlockStore();
      const coordinator = new BlockEditCoordinator(store);

      coordinator.toggleHeading(2, { start: 2, end: 15 }, text);

      expect(store.allRanges.map((b) => [b.type, b.start, b.level])).toEqual([
        ['h2', 0, 2],
        ['h2', 6, 2],
        ['h2', 13, 2],
      ]);
    });

    it('toggles the same level back off', () => {
      const store = new BlockStore();
      store.setRanges([block('h2', 0, 5, 2)]);
      const coordinator = new BlockEditCoordinator(store);

      coordinator.toggleHeading(2, caret(2), text);

      expect(store.allRanges).toEqual([]);
    });

    // Decided by the line the selection starts on, so a mixed selection
    // becomes uniform rather than each line flipping on its own.
    it('turns a mixed selection on from the start line', () => {
      const store = new BlockStore();
      store.setRanges([block('h2', 6, 12, 2)]);
      const coordinator = new BlockEditCoordinator(store);

      coordinator.toggleHeading(2, { start: 2, end: 8 }, text);

      expect(store.allRanges.map((b) => [b.type, b.start])).toEqual([
        ['h2', 0],
        ['h2', 6],
      ]);
    });

    it('replaces a heading of another level rather than clearing it', () => {
      const store = new BlockStore();
      store.setRanges([block('h1', 0, 5, 1)]);
      const coordinator = new BlockEditCoordinator(store);

      coordinator.toggleHeading(3, caret(2), text);

      expect(store.allRanges.map((b) => [b.type, b.level])).toEqual([
        ['h3', 3],
      ]);
    });

    it('replaces a list item on the line', () => {
      const store = new BlockStore();
      store.setRanges([block('unordered-list-item', 0, 5, 0)]);
      const coordinator = new BlockEditCoordinator(store);

      coordinator.toggleHeading(1, caret(2), text);

      expect(store.allRanges.map((b) => b.type)).toEqual(['h1']);
    });

    it('ignores a level no heading type covers', () => {
      const store = new BlockStore();
      store.setRanges([block('h1', 0, 5, 1)]);
      const coordinator = new BlockEditCoordinator(store);

      coordinator.toggleHeading(0, caret(2), text);
      coordinator.toggleHeading(7, caret(2), text);
      coordinator.toggleHeading(-1, caret(2), text);

      expect(store.allRanges.map((b) => [b.type, b.level])).toEqual([
        ['h1', 1],
      ]);
    });
  });
});

describe('toggleBlock with a quote', () => {
  it('quotes every line a selection touches, over their blocks, and back off', () => {
    const store = new BlockStore();
    store.setRanges([
      block('h1', 0, 5, 1),
      block('unordered-list-item', 6, 12),
    ]);
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleBlock('blockquote', 0, { start: 2, end: 8 }, text);
    expect(store.allRanges.map((b) => [b.type, b.start, b.end])).toEqual([
      ['blockquote', 0, 5],
      ['blockquote', 6, 12],
    ]);

    coordinator.toggleBlock('blockquote', 0, { start: 2, end: 8 }, text);
    expect(store.allRanges).toEqual([]);
  });

  it('clears an empty last quote line when the selection reaches the end', () => {
    const store = new BlockStore();
    store.setRanges([
      block('blockquote', 0, 1),
      block('blockquote', 2, 3),
      block('blockquote', 4, 4),
    ]);
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleBlock('blockquote', 0, { start: 0, end: 4 }, 'a\nb\n');

    expect(store.allRanges).toEqual([]);
  });

  it('quotes an empty last line too when the selection reaches the end', () => {
    const store = new BlockStore();
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleBlock('blockquote', 0, { start: 0, end: 4 }, 'a\nb\n');

    expect(store.allRanges.map((b) => [b.type, b.start, b.end])).toEqual([
      ['blockquote', 0, 1],
      ['blockquote', 2, 3],
      ['blockquote', 4, 4],
    ]);
  });

  it('keeps an empty last quote line the selection stops short of', () => {
    const store = new BlockStore();
    store.setRanges([
      block('blockquote', 0, 1),
      block('blockquote', 2, 3),
      block('blockquote', 4, 4),
    ]);
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleBlock('blockquote', 0, caret(3), 'a\nb\n');

    expect(store.allRanges.map((b) => [b.type, b.start, b.end])).toEqual([
      ['blockquote', 0, 1],
      ['blockquote', 4, 4],
    ]);
  });

  it('keeps the language of the code lines a toggle covers again', () => {
    const store = new BlockStore();
    store.setRanges([block('h1', 0, 1, 1), block('code-block', 2, 3, 0, 'js')]);
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleBlock('code-block', 0, { start: 0, end: 3 }, 'a\nb');
    expect(store.allRanges).toEqual([
      block('code-block', 0, 1),
      block('code-block', 2, 3, 0, 'js'),
    ]);

    coordinator.toggleBlock('code-block', 0, { start: 0, end: 3 }, 'a\nb');
    expect(store.allRanges).toEqual([]);
  });

  it('quotes an empty line as an anchor', () => {
    const store = new BlockStore();
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleBlock('blockquote', 0, caret(2), 'a\n\nb');

    expect(store.allRanges.map((b) => [b.type, b.start, b.end])).toEqual([
      ['blockquote', 2, 2],
    ]);
  });
});

describe('task lists', () => {
  function task(start: number, end: number, level = 0, checked = false) {
    return block('task-list-item', start, end, level, undefined, checked);
  }

  function rows(store: BlockStore) {
    return store.allRanges.map((b) => [
      b.type,
      b.start,
      b.level,
      b.checked === true,
    ]);
  }

  it('turns paragraphs and list items into unticked task items, keeping depth', () => {
    const store = new BlockStore();
    store.setRanges([
      block('ordered-list-item', 0, 5),
      block('unordered-list-item', 6, 12, 1),
    ]);
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleListType('task-list-item', { start: 0, end: 18 }, text);

    expect(rows(store)).toEqual([
      ['task-list-item', 0, 0, false],
      ['task-list-item', 6, 1, false],
      ['task-list-item', 13, 0, false],
    ]);
  });

  it('keeps a ticked item ticked when the toggle turns its lines on', () => {
    const store = new BlockStore();
    store.setRanges([task(6, 12, 0, true)]);
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleListType('task-list-item', { start: 0, end: 18 }, text);

    expect(rows(store)).toEqual([
      ['task-list-item', 0, 0, false],
      ['task-list-item', 6, 0, true],
      ['task-list-item', 13, 0, false],
    ]);
  });

  it('turns every touched line into a paragraph from a task item', () => {
    const store = new BlockStore();
    store.setRanges([task(0, 5, 0, true), block('unordered-list-item', 6, 12)]);
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleListType('task-list-item', { start: 0, end: 12 }, text);

    expect(store.allRanges).toEqual([]);
  });

  it('drops the checkbox when a ticked item becomes a bullet', () => {
    const store = new BlockStore();
    store.setRanges([task(0, 5, 0, true)]);
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleListType('unordered-list-item', caret(2), text);

    expect(store.allRanges).toEqual([block('unordered-list-item', 0, 5)]);
  });

  it('keeps the checkbox through indent and outdent', () => {
    const store = new BlockStore();
    store.setRanges([task(0, 5), task(6, 12, 0, true)]);
    const coordinator = new BlockEditCoordinator(store);

    expect(coordinator.changeListDepthBy(1, caret(8), text)).toBe(true);
    expect(rows(store)).toEqual([
      ['task-list-item', 0, 0, false],
      ['task-list-item', 6, 1, true],
    ]);

    expect(coordinator.changeListDepthBy(-1, caret(8), text)).toBe(true);
    expect(rows(store)).toEqual([
      ['task-list-item', 0, 0, false],
      ['task-list-item', 6, 0, true],
    ]);
  });

  it('ticks every touched task item when the first is unticked, and back', () => {
    const store = new BlockStore();
    store.setRanges([
      block('unordered-list-item', 0, 5),
      task(6, 12),
      task(13, 18, 0, true),
    ]);
    const coordinator = new BlockEditCoordinator(store);

    expect(
      coordinator.toggleTaskListItemChecked({ start: 0, end: 18 }, text)
    ).toBe(true);
    expect(rows(store)).toEqual([
      ['unordered-list-item', 0, 0, false],
      ['task-list-item', 6, 0, true],
      ['task-list-item', 13, 0, true],
    ]);

    expect(
      coordinator.toggleTaskListItemChecked({ start: 0, end: 18 }, text)
    ).toBe(true);
    expect(rows(store)).toEqual([
      ['unordered-list-item', 0, 0, false],
      ['task-list-item', 6, 0, false],
      ['task-list-item', 13, 0, false],
    ]);
  });

  it('unticks every touched task item when the first is ticked', () => {
    const store = new BlockStore();
    store.setRanges([task(0, 5, 0, true), task(6, 12)]);
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleTaskListItemChecked({ start: 2, end: 8 }, text);

    expect(rows(store)).toEqual([
      ['task-list-item', 0, 0, false],
      ['task-list-item', 6, 0, false],
    ]);
  });

  it('ticks only the item at a caret', () => {
    const store = new BlockStore();
    store.setRanges([task(0, 5), task(6, 12)]);
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleTaskListItemChecked(caret(8), text);

    expect(rows(store)).toEqual([
      ['task-list-item', 0, 0, false],
      ['task-list-item', 6, 0, true],
    ]);
  });

  it('ticks an empty last task item the selection reaches', () => {
    const store = new BlockStore();
    store.setRanges([task(0, 1), task(2, 2)]);
    const coordinator = new BlockEditCoordinator(store);

    coordinator.toggleTaskListItemChecked({ start: 0, end: 2 }, 'a\n');

    expect(rows(store)).toEqual([
      ['task-list-item', 0, 0, true],
      ['task-list-item', 2, 0, true],
    ]);
  });

  it('changes nothing when no task item is touched', () => {
    const store = new BlockStore();
    store.setRanges([block('unordered-list-item', 0, 5)]);
    const coordinator = new BlockEditCoordinator(store);

    expect(coordinator.toggleTaskListItemChecked(caret(2), text)).toBe(false);
    expect(store.allRanges).toEqual([block('unordered-list-item', 0, 5)]);
  });
});
