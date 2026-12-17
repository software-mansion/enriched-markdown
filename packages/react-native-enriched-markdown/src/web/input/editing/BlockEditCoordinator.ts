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
  type BlockType,
} from '../model/blocks';
import type { RangeBounds } from '../model/rangeBounds';
import { clamp } from '../utils';

function linesToClear(selection: RangeBounds, text: string): RangeBounds[] {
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
    const startBlock = this.blockStore.blockAt(selection.start, text);
    const turningOff =
      startBlock !== null &&
      startBlock.type === type &&
      startBlock.level === level;

    const lines = turningOff
      ? linesToClear(selection, text)
      : linesTouching(selection, text);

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
    const startBlock = this.blockStore.blockAt(selection.start, text);
    const turningOff = isListItem(startBlock) && startBlock.type === type;

    const lines = turningOff
      ? linesToClear(selection, text)
      : linesTouching(selection, text);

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

  // Returns false when no code block the selection touches changed.
  setCodeBlockLanguage(
    language: string,
    selection: RangeBounds,
    text: string
  ): boolean {
    const codeLines: RangeBounds[] = [];
    let changes = false;
    for (const { start } of linesTouching(selection, text)) {
      const covered = codeLines[codeLines.length - 1];
      if (covered !== undefined && start <= covered.end) {
        continue;
      }
      for (const line of this.blockStore.codeLinesAround(start, text)) {
        codeLines.push({ start: line.start, end: line.end });
        changes ||= (line.language ?? '') !== language;
      }
    }
    if (!changes) {
      return false;
    }
    this.blockStore.edit(text, (blocks) => {
      for (const { start, end } of codeLines) {
        blocks.setBlock('code-block', 0, start, end, language);
      }
    });
    return true;
  }

  toggleTaskListItemChecked(selection: RangeBounds, text: string): boolean {
    const lines = linesToClear(selection, text);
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
