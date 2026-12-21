import { lineAtPosition, type BlockStore } from '../formatting/BlockStore';
import type { FormattingStore } from '../formatting/FormattingStore';
import type { AdmonitionType } from '../../../admonitionDefaults';
import {
  admonitionTypeOf,
  codeLanguageOf,
  isAdmonition,
  isHeading,
  isTableRow,
  isTaskListItem,
} from '../model/blocks';
import {
  alignmentFromCode,
  cellAt,
  type TableAlignment,
} from '../model/tables';
import type { FormattingRange } from '../model/inlineStyles';
import type { RangeBounds } from '../model/rangeBounds';
import type { TypingAttributesController } from './TypingAttributesController';

export interface InputState {
  bold: { isActive: boolean };
  italic: { isActive: boolean };
  underline: { isActive: boolean };
  strikethrough: { isActive: boolean };
  spoiler: { isActive: boolean };
  link: { isActive: boolean; destination: string };
  heading: { isActive: boolean; level: number };
  unorderedList: { isActive: boolean; depth: number };
  orderedList: { isActive: boolean; depth: number };
  blockquote: { isActive: boolean };
  admonition: { isActive: boolean; type: AdmonitionType };
  codeBlock: { isActive: boolean; language: string };
  taskList: { isActive: boolean; depth: number; checked: boolean };
  table: {
    isActive: boolean;
    row: number;
    column: number;
    alignment: TableAlignment;
  };
}

// The link the state describes: the one covering the selection's first
// character, or, for a caret, the one it sits inside or immediately after.
//
// `rangeOfType` is end-exclusive, so a caret at a link's tail - where typing
// the link's last character leaves it - has to look one position back. Both
// natives do that retry (`ENRMLinkCoordinator`'s `linkForSelection:` falls
// back to `location - 1`, and Android routes through the same call); without
// it a shared link toolbar pre-fills on native and comes up empty on web.
function linkForSelection(
  formattingStore: FormattingStore,
  selection: RangeBounds
): FormattingRange | null {
  const atStart = formattingStore.rangeOfType('link', selection.start);
  if (atStart !== null || selection.start !== selection.end) {
    return atStart;
  }
  return selection.start === 0
    ? null
    : formattingStore.rangeOfType('link', selection.start - 1);
}

// A style is active over a selection when it covers the whole of it, and at a
// caret when it is effectively active there.
function inlineStates(
  formattingStore: FormattingStore,
  typing: TypingAttributesController,
  selection: RangeBounds,
  text: string
): Pick<
  InputState,
  'bold' | 'italic' | 'underline' | 'strikethrough' | 'spoiler' | 'link'
> {
  const active = (type: Parameters<FormattingStore['isStyleActive']>[0]) =>
    selection.start === selection.end
      ? typing.isEffectiveStyleActive(type, selection.start)
      : formattingStore.isStyleFullyActive(
          type,
          selection.start,
          selection.end,
          text
        );
  const link = linkForSelection(formattingStore, selection);
  return {
    bold: { isActive: active('strong') },
    italic: { isActive: active('em') },
    underline: { isActive: active('underline') },
    strikethrough: { isActive: active('strikethrough') },
    spoiler: { isActive: active('spoiler') },
    // A caret reads its link off the same lookup the destination comes from,
    // so the two agree; a selection keeps the whole-coverage rule. With no
    // link the destination is `""`, as for a link with an empty url.
    link: {
      isActive:
        selection.start === selection.end ? link !== null : active('link'),
      destination: link?.url ?? '',
    },
  };
}

export function buildInputState(
  formattingStore: FormattingStore,
  blockStore: BlockStore,
  typing: TypingAttributesController,
  selection: RangeBounds,
  text: string
): InputState {
  const block = blockStore.blockAt(selection.start, text);
  const headingLevel = isHeading(block) ? block.level : 0;
  const unordered = block?.type === 'unordered-list-item';
  const ordered = block?.type === 'ordered-list-item';
  const blockquote = block?.type === 'blockquote';
  const task = isTaskListItem(block);
  const column = isTableRow(block)
    ? cellAt(text, lineAtPosition(selection.start, text), selection.start).index
    : 0;
  return {
    ...inlineStates(formattingStore, typing, selection, text),
    heading: { isActive: headingLevel > 0, level: headingLevel },
    unorderedList: { isActive: unordered, depth: unordered ? block.level : 0 },
    orderedList: { isActive: ordered, depth: ordered ? block.level : 0 },
    blockquote: { isActive: blockquote },
    admonition: {
      isActive: isAdmonition(block),
      type: admonitionTypeOf(isAdmonition(block) ? block.level : 0),
    },
    codeBlock: {
      isActive: block?.type === 'code-block',
      language: codeLanguageOf(
        blockStore.codeLinesAround(selection.start, text)
      ),
    },
    taskList: {
      isActive: task,
      depth: task ? block.level : 0,
      checked: block?.checked === true,
    },
    table: {
      isActive: isTableRow(block),
      row: isTableRow(block) ? block.ordinal - 1 : 0,
      column,
      alignment: isTableRow(block)
        ? alignmentFromCode(block.alignments?.[column])
        : 'none',
    },
  };
}

// `satisfies` makes the compiler reject a key missing from `InputState`, so a
// field added there cannot be skipped by the comparison and go unreported.
const INPUT_STATE_KEYS = Object.keys({
  bold: true,
  italic: true,
  underline: true,
  strikethrough: true,
  spoiler: true,
  link: true,
  heading: true,
  unorderedList: true,
  orderedList: true,
  blockquote: true,
  admonition: true,
  codeBlock: true,
  taskList: true,
  table: true,
} satisfies Record<keyof InputState, true>) as (keyof InputState)[];

export function sameInputState(a: InputState, b: InputState): boolean {
  for (const key of INPUT_STATE_KEYS) {
    const before: Record<string, unknown> = a[key];
    const after: Record<string, unknown> = b[key];
    for (const field in before) {
      if (before[field] !== after[field]) {
        return false;
      }
    }
  }
  return true;
}

// A copy sharing nothing with `state`, for handing to a consumer.
export function copyInputState(state: InputState): InputState {
  const copy = {} as Record<keyof InputState, unknown>;
  for (const key of INPUT_STATE_KEYS) {
    copy[key] = { ...state[key] };
  }
  return copy as InputState;
}
