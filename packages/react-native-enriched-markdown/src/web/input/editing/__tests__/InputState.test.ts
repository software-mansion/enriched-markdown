import {
  buildInputState,
  sameInputState,
  type InputState,
} from '../InputState';
import { TypingAttributesController } from '../TypingAttributesController';
import { BlockStore } from '../../formatting/BlockStore';
import { FormattingStore } from '../../formatting/FormattingStore';
import { createBlockRange as block } from '../../model/blocks';
import { createFormattingRange as range } from '../../model/inlineStyles';

// "stack\nreview\nmerge": 0-5 | 6-12 | 13-18
const text = 'stack\nreview\nmerge';

function build(
  setup: {
    styles?: ReturnType<typeof range>[];
    blocks?: ReturnType<typeof block>[];
    toggle?: { type: 'strong' };
  },
  selection: { start: number; end: number }
): InputState {
  const formatting = new FormattingStore();
  formatting.setRanges(setup.styles ?? []);
  const blocks = new BlockStore();
  blocks.setRanges(setup.blocks ?? []);
  const typing = new TypingAttributesController(formatting);
  if (setup.toggle) {
    typing.toggleStyle(setup.toggle.type, selection.start);
  }
  return buildInputState(formatting, blocks, typing, selection, text);
}

describe('buildInputState', () => {
  it('reports an inline style covering the whole selection', () => {
    const state = build(
      { styles: [range('strong', 0, 5)] },
      { start: 1, end: 4 }
    );

    expect(state.bold.isActive).toBe(true);
  });

  // Matching the natives: a toolbar shows bold on only when every selected
  // character is bold, so a partial run reads as off.
  it('reports an inline style covering only part of the selection as off', () => {
    const state = build(
      { styles: [range('strong', 0, 3)] },
      { start: 1, end: 5 }
    );

    expect(state.bold.isActive).toBe(false);
  });

  it('reads a caret through the pending typing attributes', () => {
    const pendingOn = build(
      { toggle: { type: 'strong' } },
      { start: 2, end: 2 }
    );
    expect(pendingOn.bold.isActive).toBe(true);

    const pendingOff = build(
      {
        styles: [range('strong', 0, 5)],
        toggle: { type: 'strong' },
      },
      { start: 2, end: 2 }
    );
    expect(pendingOff.bold.isActive).toBe(false);
  });

  it('reads a selection from the store, ignoring pending attributes', () => {
    const state = build({ toggle: { type: 'strong' } }, { start: 1, end: 4 });

    expect(state.bold.isActive).toBe(false);
  });

  it('reports every inline style it carries', () => {
    const state = build(
      {
        styles: [
          range('em', 0, 5),
          range('underline', 0, 5),
          range('strikethrough', 0, 5),
          range('spoiler', 0, 5),
          range('link', 0, 5),
        ],
      },
      { start: 1, end: 4 }
    );

    expect([
      state.italic.isActive,
      state.underline.isActive,
      state.strikethrough.isActive,
      state.spoiler.isActive,
      state.link.isActive,
    ]).toEqual([true, true, true, true, true]);
  });

  // `rangeOfType` is end-exclusive, and a caret right after a link is where
  // it lands once the link's last character is typed - the most common moment
  // for a toolbar to ask. Both natives retry one position back
  // (`ENRMLinkCoordinator.linkForSelection:`), so web does too, or a shared
  // link toolbar would pre-fill on native and come up empty here.
  it('reports the link a caret sits inside', () => {
    const state = build(
      { styles: [range('link', 0, 5, 'https://x.test')] },
      {
        start: 2,
        end: 2,
      }
    );

    expect(state.link).toEqual({
      isActive: true,
      destination: 'https://x.test',
    });
  });

  it('reports the link a caret sits right after', () => {
    const state = build(
      { styles: [range('link', 0, 5, 'https://x.test')] },
      {
        start: 5,
        end: 5,
      }
    );

    expect(state.link).toEqual({
      isActive: true,
      destination: 'https://x.test',
    });
  });

  it('reports no link for a caret one position further out', () => {
    const state = build(
      { styles: [range('link', 0, 5, 'https://x.test')] },
      {
        start: 6,
        end: 6,
      }
    );

    expect(state.link).toEqual({ isActive: false, destination: '' });
  });

  it('does not look behind the start of the buffer', () => {
    const state = build({}, { start: 0, end: 0 });

    expect(state.link).toEqual({ isActive: false, destination: '' });
  });

  // A selection keeps the whole-coverage rule the other inline styles follow,
  // and reports the link under its first character either way.
  it('reports a partially covered link as off, with its destination', () => {
    const state = build(
      { styles: [range('link', 0, 3, 'https://x.test')] },
      {
        start: 1,
        end: 5,
      }
    );

    expect(state.link).toEqual({
      isActive: false,
      destination: 'https://x.test',
    });
  });

  it('reports the heading level on the line', () => {
    const state = build(
      { blocks: [block('h3', 0, 5, 3)] },
      { start: 2, end: 2 }
    );

    expect(state.heading).toEqual({ isActive: true, level: 3 });
  });

  it('reports no heading on a plain line', () => {
    const state = build({}, { start: 2, end: 2 });

    expect(state.heading).toEqual({ isActive: false, level: 0 });
  });

  it('reports the list type and depth on the line', () => {
    const unordered = build(
      { blocks: [block('unordered-list-item', 0, 5, 0)] },
      { start: 2, end: 2 }
    );
    expect(unordered.unorderedList).toEqual({ isActive: true, depth: 0 });
    expect(unordered.orderedList).toEqual({ isActive: false, depth: 0 });

    const ordered = build(
      {
        blocks: [
          block('ordered-list-item', 0, 5, 0),
          block('ordered-list-item', 6, 12, 1),
        ],
      },
      { start: 8, end: 8 }
    );
    expect(ordered.orderedList).toEqual({ isActive: true, depth: 1 });
    expect(ordered.unorderedList).toEqual({ isActive: false, depth: 0 });
  });

  it('reports a quote on the line', () => {
    const quoted = build(
      { blocks: [block('blockquote', 0, 5)] },
      { start: 2, end: 2 }
    );
    expect(quoted.blockquote).toEqual({ isActive: true });
    expect(build({}, { start: 2, end: 2 }).blockquote).toEqual({
      isActive: false,
    });
  });

  it('reports an admonition and its type on the line', () => {
    const warning = build(
      { blocks: [block('admonition', 0, 5, 3)] },
      { start: 2, end: 2 }
    );
    expect(warning.admonition).toEqual({ isActive: true, type: 'warning' });
    expect(warning.blockquote).toEqual({ isActive: false });
    expect(build({}, { start: 2, end: 2 }).admonition).toEqual({
      isActive: false,
      type: 'note',
    });
  });

  it('reports a code block on the line', () => {
    const code = build(
      { blocks: [block('code-block', 0, 5, 0, 'js')] },
      { start: 2, end: 2 }
    );
    expect(code.codeBlock).toEqual({ isActive: true, language: 'js' });
    expect(code.blockquote).toEqual({ isActive: false });
    expect(build({}, { start: 2, end: 2 }).codeBlock).toEqual({
      isActive: false,
      language: '',
    });
  });

  it('reports a task item with its depth and checkbox', () => {
    const ticked = build(
      {
        blocks: [
          block('task-list-item', 0, 5),
          block('task-list-item', 6, 12, 1, undefined, true),
        ],
      },
      { start: 8, end: 8 }
    );
    expect(ticked.taskList).toEqual({
      isActive: true,
      depth: 1,
      checked: true,
    });
    expect(ticked.unorderedList).toEqual({ isActive: false, depth: 0 });

    const open = build(
      { blocks: [block('task-list-item', 0, 5)] },
      { start: 2, end: 2 }
    );
    expect(open.taskList).toEqual({ isActive: true, depth: 0, checked: false });

    const bullet = build(
      { blocks: [block('unordered-list-item', 0, 5)] },
      { start: 2, end: 2 }
    );
    expect(bullet.taskList).toEqual({
      isActive: false,
      depth: 0,
      checked: false,
    });
  });

  // The block state follows the line the selection starts on, the same line
  // every block command decides from.
  it('takes the block from the line the selection starts on', () => {
    const state = build(
      { blocks: [block('h1', 0, 5, 1), block('h2', 6, 12, 2)] },
      { start: 2, end: 8 }
    );

    expect(state.heading.level).toBe(1);
  });
});

describe('sameInputState', () => {
  const base = build({}, { start: 0, end: 0 });

  it('holds for two states built the same way', () => {
    expect(sameInputState(base, build({}, { start: 0, end: 0 }))).toBe(true);
  });

  // `sameInputState` gates `onChangeState`: a field it skipped would make the
  // event stop firing whenever only that field changes, silently. This walks
  // the state it is given, so a new field is covered on arrival.
  it('compares every field the state carries', () => {
    const groups = Object.entries(base) as [
      string,
      Record<string, boolean | number>,
    ][];
    for (const [group, values] of groups) {
      for (const [field, value] of Object.entries(values)) {
        const changed = {
          ...base,
          [group]: {
            ...values,
            [field]: typeof value === 'boolean' ? !value : value + 1,
          },
        };

        expect({
          group,
          field,
          same: sameInputState(base, changed as InputState),
        }).toEqual({ group, field, same: false });
      }
    }
  });
});
