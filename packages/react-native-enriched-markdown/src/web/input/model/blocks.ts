import {
  ADMONITION_TYPES,
  type AdmonitionType,
} from '../../../admonitionDefaults';
import type { RangeBounds } from './rangeBounds';

// Line-scoped block types, in the order of the C++ `BlockType` values. Every
// line is a paragraph until a block handler claims it.
export const BLOCK_TYPES = [
  'paragraph',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'unordered-list-item',
  'ordered-list-item',
  'blockquote',
  'code-block',
  'task-list-item',
  'table-row',
  'admonition',
] as const;

export type BlockType = (typeof BLOCK_TYPES)[number];

export const HEADING_BLOCK_TYPES = [
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
] as const;

export const LIST_ITEM_BLOCK_TYPES: ReadonlySet<BlockType> = new Set([
  'unordered-list-item',
  'ordered-list-item',
  'task-list-item',
]);

// Block types whose emptied line persists as a zero-length anchor (an emptied
// heading stays a heading, an emptied list item keeps its marker).
export const ANCHORED_BLOCK_TYPES: ReadonlySet<BlockType> = new Set([
  ...HEADING_BLOCK_TYPES,
  ...LIST_ITEM_BLOCK_TYPES,
  'blockquote',
  'code-block',
  'table-row',
  'admonition',
]);

export function isListItem(block: BlockRange | null): block is BlockRange {
  return block !== null && LIST_ITEM_BLOCK_TYPES.has(block.type);
}

export function isTaskListItem(block: BlockRange | null): block is BlockRange {
  return block !== null && block.type === 'task-list-item';
}

export function isBlockquote(block: BlockRange | null): block is BlockRange {
  return block !== null && block.type === 'blockquote';
}

export function isAdmonition(block: BlockRange | null): block is BlockRange {
  return block !== null && block.type === 'admonition';
}

// An admonition line keeps its type in `level`, as an index of
// `ADMONITION_TYPES`.
export function admonitionTypeOf(level: number): AdmonitionType {
  return ADMONITION_TYPES[level] ?? 'note';
}

export function admonitionLevelOf(type: AdmonitionType): number {
  return Math.max(ADMONITION_TYPES.indexOf(type), 0);
}

export function isCodeBlock(block: BlockRange | null): block is BlockRange {
  return block !== null && block.type === 'code-block';
}

// A code block has one language: the first one its lines carry, the one the
// serializer writes after the opening fence.
export function codeLanguageOf(
  lines: readonly Pick<BlockRange, 'language'>[]
): string {
  return lines.find((line) => line.language)?.language ?? '';
}

export function isTableRow(block: BlockRange | null): block is BlockRange {
  return block !== null && block.type === 'table-row';
}

// Enter carries these onto the new line; on an empty line it ends them.
export function continuesOnNewline(
  block: BlockRange | null
): block is BlockRange {
  return (
    isListItem(block) ||
    isBlockquote(block) ||
    isAdmonition(block) ||
    isCodeBlock(block)
  );
}

const HEADING_BLOCK_TYPES_SET: ReadonlySet<BlockType> = new Set(
  HEADING_BLOCK_TYPES
);

export function isHeading(block: BlockRange | null): block is BlockRange {
  return block !== null && HEADING_BLOCK_TYPES_SET.has(block.type);
}

export function blockTypeForHeadingLevel(level: number): BlockType | null {
  return HEADING_BLOCK_TYPES[level - 1] ?? null;
}

// Maximum list nesting depth (0-based).
export const MAX_LIST_DEPTH = 5;

// A list line at depth d is indented (d + 1) * LIST_INDENT_PER_DEPTH px and
// its marker draws in the last slot (mirrors kENRMListIndentPerDepth).
export const LIST_INDENT_PER_DEPTH = 18;

// `level` is a generic payload: headings keep the H-level (1-6), list items
// their nesting depth, admonition lines their type. `ordinal` is the 1-based position of an ordered list
// item among adjacent siblings at the same depth, recomputed by the store.
// `language` is the word after a code block's opening fence. `checked` is
// set on a ticked task list item.
//
// A table row is one line with a tab between its cells, and adjacent rows are
// one table. `ordinal` is the row's 1-based position in it, so 1 is the
// header. `alignments` has one character per column (`l`, `c`, `r`, or `-`
// for none) and the store keeps it the same on every row of a table.
export interface BlockRange extends RangeBounds {
  type: BlockType;
  level: number;
  ordinal: number;
  language?: string;
  checked?: boolean;
  alignments?: string;
}

// The one string a block carries, as the core's records do: a table row's
// alignments, any other block's language.
export function blockWord(
  block: Pick<BlockRange, 'type' | 'language' | 'alignments'>
): string | undefined {
  return block.type === 'table-row' ? block.alignments : block.language;
}

export function createBlockRange(
  type: BlockType,
  start: number,
  end: number,
  level = 0,
  word?: string,
  checked = false
): BlockRange {
  const block: BlockRange = { type, start, end, level, ordinal: 1 };
  if (word !== undefined && word.length > 0) {
    if (type === 'table-row') {
      block.alignments = word;
    } else {
      block.language = word;
    }
  }
  if (checked && type === 'task-list-item') {
    block.checked = true;
  }
  return block;
}
