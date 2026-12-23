import {
  lineAtPosition,
  linesTouching,
  type BlockStore,
} from '../formatting/BlockStore';
import {
  blockTypeForHeadingLevel,
  isListItem,
  isTableRow,
  isTaskListItem,
  MAX_LIST_DEPTH,
  type BlockRange,
  type BlockType,
} from '../model/blocks';
import type { RangeBounds } from '../model/rangeBounds';
import { clamp } from '../utils';

function selectedLines(selection: RangeBounds, text: string): RangeBounds[] {
  const lines = linesTouching(selection, text);
  const reachesEmptyLastLine =
    selection.end > selection.start &&
    selection.end === text.length &&
    text.endsWith('\n');
  if (reachesEmptyLastLine) {
    lines.push(lineAtPosition(text.length, text));
  }
  return lines;
}

export class BlockEditCoordinator {
  private readonly blockStore: BlockStore;

  constructor(blockStore: BlockStore) {
    this.blockStore = blockStore;
  }

  // A table row stays a table row: the block commands leave it alone.
  touchesOnlyTableRows(selection: RangeBounds, text: string): boolean {
    return linesTouching(selection, text).every((line) =>
      isTableRow(this.blockStore.blockStartingAt(line.start))
    );
  }

  // Returns whether the model actually changed. The depth is clamped here and
  // again by the store's ancestry pass (at most one level below the item
  // above), so a write can still land on the depth the item already had -
  // indenting the first item of a list is the common case. Only comparing
  // depths after the writes tells.
  changeListDepthBy(
    delta: number,
    selection: RangeBounds,
    text: string
  ): boolean {
    const startBlock = this.blockStore.blockAt(selection.start, text);
    if (!isListItem(startBlock)) {
      // Indenting a plain paragraph starts a list; a heading stays put.
      if (delta > 0 && startBlock === null) {
        this.toggleListType('unordered-list-item', selection, text);
        return true;
      }
      return false;
    }
    if (delta < 0 && startBlock.level === 0) {
      this.toggleListType(startBlock.type, selection, text);
      return true;
    }

    const lines = linesTouching(selection, text);
    const depthsBefore = lines.map((line) => this.listDepthAt(line.start));

    this.blockStore.edit(text, (blocks) =>
      blocks.rewriteLines(lines, (_line, existing) =>
        isListItem(existing)
          ? {
              ...existing,
              level: clamp(existing.level + delta, 0, MAX_LIST_DEPTH),
            }
          : existing
      )
    );

    return lines.some(
      (line, index) => this.listDepthAt(line.start) !== depthsBefore[index]
    );
  }

  private listDepthAt(lineStart: number): number | null {
    const block = this.blockStore.blockStartingAt(lineStart);
    return isListItem(block) ? block.level : null;
  }

  // Returns false when `level` names no heading and nothing was touched.
  toggleHeading(level: number, selection: RangeBounds, text: string): boolean {
    const type = blockTypeForHeadingLevel(level);
    if (type === null) {
      return false;
    }
    this.toggleBlock(type, level, selection, text);
    return true;
  }

  toggleBlock(
    type: BlockType,
    level: number,
    selection: RangeBounds,
    text: string
  ): void {
    const startBlock = this.blockDecidingToggle(selection, text);
    const turningOff =
      startBlock !== null &&
      startBlock.type === type &&
      startBlock.level === level;

    const lines = selectedLines(selection, text);

    this.blockStore.edit(text, (blocks) =>
      blocks.rewriteLines(lines, (_line, existing) => {
        if (existing?.type === 'table-row') {
          return existing;
        }
        if (turningOff) {
          return null;
        }
        return existing?.type === type && existing.level === level
          ? existing
          : { type, level };
      })
    );
  }

  toggleListType(type: BlockType, selection: RangeBounds, text: string): void {
    const startBlock = this.blockDecidingToggle(selection, text);
    const turningOff = isListItem(startBlock) && startBlock.type === type;

    const lines = selectedLines(selection, text);

    this.blockStore.edit(text, (blocks) =>
      blocks.rewriteLines(lines, (_line, existing) => {
        if (existing?.type === 'table-row') {
          return existing;
        }
        if (turningOff) {
          return null;
        }
        if (existing?.type === type) {
          return existing;
        }
        return { type, level: isListItem(existing) ? existing.level : 0 };
      })
    );
  }

  // The first selected line outside a table: a row never carries the block.
  private blockDecidingToggle(
    selection: RangeBounds,
    text: string
  ): BlockRange | null {
    const line = selectedLines(selection, text).find(
      (one) => !isTableRow(this.blockStore.blockStartingAt(one.start))
    );
    return line === undefined
      ? this.blockStore.blockAt(selection.start, text)
      : this.blockStore.blockStartingAt(line.start);
  }

  toggleTaskListItemChecked(selection: RangeBounds, text: string): boolean {
    const lines = selectedLines(selection, text);
    const first = lines
      .map((line) => this.blockStore.blockStartingAt(line.start))
      .find(isTaskListItem);
    if (first === undefined) {
      return false;
    }
    const checked = first.checked !== true;
    this.blockStore.edit(text, (blocks) =>
      blocks.rewriteLines(lines, (_line, existing) =>
        isTaskListItem(existing) ? { ...existing, checked } : existing
      )
    );
    return true;
  }
}
