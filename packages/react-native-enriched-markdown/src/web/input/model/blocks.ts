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
  'horizontal-rule',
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

export function isCodeBlock(block: BlockRange | null): block is BlockRange {
  return block !== null && block.type === 'code-block';
}

// A rule's line holds this one character and nothing else; images use the
// same one.
export const HORIZONTAL_RULE_PLACEHOLDER = '\uFFFC';

export function isHorizontalRule(block: BlockRange | null): boolean {
  return block?.type === 'horizontal-rule';
}

// Enter carries these onto the new line; on an empty line it ends them.
export function continuesOnNewline(
  block: BlockRange | null
): block is BlockRange {
  return isListItem(block) || isBlockquote(block) || isCodeBlock(block);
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
// their nesting depth. `ordinal` is the 1-based position of an ordered list
// item among adjacent siblings at the same depth, recomputed by the store.
// `language` is the word after a code block's opening fence. `checked` is
// set on a ticked task list item.
export interface BlockRange extends RangeBounds {
  type: BlockType;
  level: number;
  ordinal: number;
  language?: string;
  checked?: boolean;
}

export function createBlockRange(
  type: BlockType,
  start: number,
  end: number,
  level = 0,
  language?: string,
  checked = false
): BlockRange {
  const block: BlockRange = { type, start, end, level, ordinal: 1 };
  if (language !== undefined && language.length > 0) {
    block.language = language;
  }
  if (checked && type === 'task-list-item') {
    block.checked = true;
  }
  return block;
}
