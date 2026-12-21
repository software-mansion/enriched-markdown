import type { AdmonitionType } from '../../../admonitionDefaults';
import {
  BlockStore,
  lineAtPosition,
  linesTouching,
  type BlockWriter,
} from '../formatting/BlockStore';
import { FormattingStore } from '../formatting/FormattingStore';
import { MAX_TABLE_SIZE } from '../../../tableAlignment';
import {
  parseToPlainTextAndRanges,
  type ParseResult,
} from '../formatting/InputParser';
import { serializeOrPlainText } from '../formatting/MarkdownSerializer';
import { isInputCoreLoaded } from '../formatting/inputCore';
import { subscribe as subscribeToHighlighting } from '../../codeHighlight';
import { loadParser } from '../../parseMarkdown';
import type { RangeBounds } from '../model/rangeBounds';
import type { TextEdit } from '../model/textEdit';
import {
  DomRenderer,
  isImageRun,
  isTableCell,
  TIGHT_TABLES_ATTRIBUTE,
} from '../render/DomRenderer';
import {
  computeStyleRuns,
  ParagraphProjector,
} from '../render/InputProjection';
import { CodeTokenPainter } from '../render/CodeTokenPainter';
import { ENRM_INPUT_CLASS, injectInputStyles } from '../render/inputStyles';
import {
  admonitionLevelOf,
  blockWord,
  continuesOnNewline,
  createBlockRange,
  isAdmonition,
  isBlockquote,
  isCodeBlock,
  isListItem,
  isTableRow,
  LIST_INDENT_PER_DEPTH,
  type BlockRange,
  type BlockType,
} from '../model/blocks';
import {
  createImageRange,
  IMAGE_PLACEHOLDER,
  type PendingStyleType,
} from '../model/inlineStyles';
import {
  alignmentCode,
  alignmentsForColumns,
  cellAt,
  cellByIndex,
  cellCount,
  emptyRowText,
  isEmptyRow,
  lastCell,
  TABLE_CELL_SEPARATOR,
  withoutCellBreaks,
  type TableAlignment,
  type TableCell,
} from '../model/tables';
import { BlockEditCoordinator } from './BlockEditCoordinator';
import {
  EditHistory,
  type EditKind,
  type HistoryState,
  type ModelSnapshot,
} from './EditHistory';
import { EditPipeline } from './EditPipeline';
import { EditSession } from './EditSession';
import {
  nativeEditLanded,
  planNativeEdit,
  spansMatchRuns,
  type NativeEdit,
} from './NativeEdit';
import {
  isCaret,
  SelectionMapper,
  shownText,
  textLengthBefore,
  type DomPosition,
} from './SelectionMapper';
import { TypingAttributesController } from './TypingAttributesController';
import {
  buildInputState,
  copyInputState,
  sameInputState,
  type InputState,
} from './InputState';
import {
  clamp,
  codePointBoundaryAtOrBefore,
  graphemeLengthBefore,
  graphemeLengthAfter,
  isCodePointBoundary,
  isWhitespace,
} from '../utils';

// Natives use a private pasteboard type; on the web `text/markdown` is the
// standard one, so other editors can read it too.
const MARKDOWN_MIME_TYPE = 'text/markdown';

// The table around a position: its row lines from the top, and the row and
// cell holding the position. `alignments` has one character per column.
interface TableAtPosition {
  rows: RangeBounds[];
  rowIndex: number;
  cell: TableCell;
  columns: number;
  alignments: string;
}

// Edits in order, each against the text the one before it left, then the block
// writes of `finish`, which returns where the caret goes.
interface TableEdit {
  edits: TextEdit[];
  caret?: number;
  finish?: (blocks: BlockWriter) => number;
}

function isTableWithin({ rows, rowIndex }: TableAtPosition, end: number) {
  return rowIndex === 0 && rows[rows.length - 1]!.end <= end;
}

function writeBlock(
  blocks: BlockWriter,
  lineStart: number,
  block: BlockRange | null
): void {
  if (block === null) {
    blocks.removeBlock(lineStart, lineStart);
  } else {
    blocks.setBlock(
      block.type,
      block.level,
      lineStart,
      lineStart,
      blockWord(block),
      block.checked
    );
  }
}

// A paste is an event: nothing awaits its parse to take a failure.
function reportPasteError(error: unknown): void {
  console.error('[EnrichedMarkdown - InputHost] paste failed', error);
}

// Typed per event, so a table entry cannot pair a handler with the wrong one.
type ListenerEntry<EventMap> = {
  [K in keyof EventMap & string]: [K, (event: EventMap[K]) => void];
}[keyof EventMap & string];

export interface CaretRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface InputHostCallbacks {
  onChangeText?: (text: string) => void;
  onChangeSelection?: (selection: RangeBounds) => void;
  onChangeState?: (state: InputState) => void;
  onChangeMarkdown?: (markdown: string) => void;
  onChangeHistoryState?: (state: HistoryState) => void;
}

export interface InputHostOptions {
  // Left to the browser when unset, which is what native does too: the OS
  // keyboard spellchecks normally there. `false` turns it off, along with the
  // squiggles under anything markdown-ish.
  spellCheck?: boolean;
}

export class InputHost {
  private readonly root: HTMLElement;
  private readonly callbacks: InputHostCallbacks;
  private readonly formattingStore = new FormattingStore();
  private readonly blockStore = new BlockStore();
  // Told about every text and style change as it happens (`applyModelEdit`,
  // `toggleInlineStyle`), so a render re-projects only the touched lines.
  private readonly projector = new ParagraphProjector(this.formattingStore);
  private readonly session = new EditSession();
  private readonly history = new EditHistory();
  private readonly pipeline: EditPipeline;
  private readonly blockCoordinator: BlockEditCoordinator;
  private readonly typing: TypingAttributesController;
  private readonly renderer: DomRenderer;
  private readonly mapper: SelectionMapper;
  private readonly codeTokens: CodeTokenPainter;
  private unsubscribeFromHighlighting: (() => void) | undefined;
  // The only attributes teardown removes. `data-empty` is listed from the
  // start because `render` toggles it rather than setting it.
  private readonly ownedAttributes: string[] = [
    'data-empty',
    TIGHT_TABLES_ATTRIBUTE,
  ];
  private readonly rootListeners: ListenerEntry<HTMLElementEventMap>[];
  private readonly documentListeners: ListenerEntry<DocumentEventMap>[];

  private text = '';
  private selection: RangeBounds = { start: 0, end: 0 };
  private selectionBackward = false;
  // Work that would write the DOM while an IME owns it - commands, imports,
  // imperative selection moves - waits here for the composition to end.
  private deferredUntilCompositionEnd: Array<() => void> = [];
  // Links snap only once a drag ends (as on iOS); rewriting the selection
  // mid-drag fights the browser for its anchor.
  private pointerSelecting = false;
  private checkboxPressed = false;
  private checkboxPressLineStart: number | null = null;
  // An edit the browser was left to perform (see `NativeEdit`), already in
  // the model and waiting for its `input` to be checked and rendered.
  private pendingNativeEdit: { edit: NativeEdit; runCount: number } | null =
    null;
  private destroyed = false;
  private resizeObserver: ResizeObserver | undefined;
  private attached = false;
  // Lets an import still parsing tell that a later one has overtaken it. Only
  // imports count: a user edit cannot race an import, because the editor is
  // inert while one is parsing.
  private importGeneration = 0;
  private pendingImports = 0;
  private editable = true;
  private markdownEmitEnabled = true;
  private lastEmittedMarkdown: string | null = null;
  private lastEmittedState: InputState | null = null;
  private lastEmittedHistory: HistoryState = { canUndo: false, canRedo: false };
  // WebKit raises one `historyUndo` per entry on its own stack for a single
  // Undo command once a scripted render has split that stack, so only the
  // first history input in a task is a step the user asked for.
  private historyInputPending = false;

  constructor(
    root: HTMLElement,
    callbacks: InputHostCallbacks = {},
    options: InputHostOptions = {}
  ) {
    this.root = root;
    this.callbacks = callbacks;
    this.pipeline = new EditPipeline(this.formattingStore, this.blockStore);
    this.blockCoordinator = new BlockEditCoordinator(this.blockStore);
    this.typing = new TypingAttributesController(this.formattingStore);
    this.renderer = new DomRenderer(root);
    this.mapper = new SelectionMapper(root, this.renderer);
    this.codeTokens = new CodeTokenPainter(root, this.renderer);
    // Built here rather than as field initializers: the handlers are fields
    // declared further down, so they do not exist yet when those run.
    this.rootListeners = [
      ['beforeinput', this.handleBeforeInput],
      ['input', this.handleInput],
      ['keydown', this.handleKeyDown],
      ['pointerdown', this.handlePointerDown],
      ['mousedown', this.handleMouseDown],
      ['click', this.handleClick],
      ['compositionstart', this.handleCompositionStart],
      ['compositionend', this.handleCompositionEnd],
      ['focus', this.handleFocus],
      ['blur', this.handleBlur],
      ['copy', this.handleCopy],
      ['cut', this.handleCut],
      ['paste', this.handlePaste],
    ];
    this.documentListeners = [
      ['selectionchange', this.handleSelectionChange],
      ['pointerup', this.handlePointerUp],
      ['pointercancel', this.handlePointerUp],
    ];

    injectInputStyles();
    root.classList.add(ENRM_INPUT_CLASS);
    this.setOwnedAttribute('contenteditable', 'true');
    // A consumer may be passing these through as props; theirs wins, and
    // `destroy` leaves it in place.
    if (setAttributeIfAbsent(root, 'role', 'textbox')) {
      this.ownedAttributes.push('role');
    }
    if (setAttributeIfAbsent(root, 'aria-multiline', 'true')) {
      this.ownedAttributes.push('aria-multiline');
    }
    if (options.spellCheck !== undefined) {
      root.setAttribute('spellcheck', String(options.spellCheck));
      this.ownedAttributes.push('spellcheck');
    }
    // Not configurable, unlike spellcheck: grammar and translation extensions
    // rewrite the text nodes under us, and nothing in this model can see that
    // happen.
    this.setOwnedAttribute('data-gramm', 'false');
    this.setOwnedAttribute('translate', 'no');

    this.addListeners();
    this.render();
    this.loadInputCore();
  }

  // The markdown comes from the C++ core in the WASM module, which loads
  // asynchronously while `getMarkdown` is synchronous. Loading starts here, and
  // `onChangeMarkdown` is held until it settles, then emits once with the
  // current value. A failed load settles too: the value then goes out as the
  // plain text `getMarkdown` falls back to. A host detached when it settles
  // keeps the edit held and emits it from `attach`.
  private inputCoreSettled = isInputCoreLoaded();
  private markdownEmitHeld = false;

  private loadInputCore(): void {
    if (this.inputCoreSettled) {
      return;
    }
    const settle = () => {
      this.inputCoreSettled = true;
      this.flushHeldMarkdown();
    };
    loadParser().then(settle, settle);
  }

  private flushHeldMarkdown(): void {
    if (
      this.markdownEmitHeld &&
      this.inputCoreSettled &&
      this.attached &&
      !this.destroyed
    ) {
      this.markdownEmitHeld = false;
      this.emitMarkdown();
    }
  }

  // Keeps the document, its DOM and the undo history, so that `attach` picks
  // up where this left off. React tears a layout effect down and runs it
  // again over the same node - an `<Activity>` hidden and shown, a Suspense
  // boundary suspending again, StrictMode's double run - and destroying the
  // host there would throw the user's text away.
  detach(): void {
    if (this.destroyed || !this.attached) {
      return;
    }
    // Nothing will report these once the listeners are gone.
    this.settleNativeEdit();
    if (this.session.isComposing) {
      this.endComposition();
    }
    this.pointerSelecting = false;
    this.checkboxPressed = false;
    this.checkboxPressLineStart = null;
    this.removeListeners();
    // A node left in the page (hidden, or kept by whoever owns it) must not
    // take typing that nothing would see. `attach` restores both.
    this.root.removeAttribute('contenteditable');
    this.root.removeAttribute('data-empty');
  }

  attach(): void {
    if (this.destroyed || this.attached) {
      return;
    }
    this.addListeners();
    this.setEditable(this.editable);
    // Whatever touched the DOM while nothing was listening is undone: the
    // renderer rebuilds lines that no longer match what it rendered. This
    // also puts `data-empty` back.
    this.render();
    this.flushHeldMarkdown();
  }

  get isAttached(): boolean {
    return this.attached;
  }

  private addListeners(): void {
    const root = this.root;
    for (const [type, listener] of this.rootListeners) {
      root.addEventListener(type, listener as EventListener);
    }
    for (const [type, listener] of this.documentListeners) {
      root.ownerDocument.addEventListener(type, listener as EventListener);
    }
    if (typeof ResizeObserver !== 'undefined') {
      // A frame later: the fit can change the height of the observed root.
      this.resizeObserver = new ResizeObserver(() =>
        requestAnimationFrame(() => this.renderer.fitTablesToWidth())
      );
      this.resizeObserver.observe(root);
    }
    this.unsubscribeFromHighlighting = subscribeToHighlighting(
      this.handleHighlightingChange
    );
    this.attached = true;
  }

  private removeListeners(): void {
    const root = this.root;
    for (const [type, listener] of this.rootListeners) {
      root.removeEventListener(type, listener as EventListener);
    }
    for (const [type, listener] of this.documentListeners) {
      root.ownerDocument.removeEventListener(type, listener as EventListener);
    }
    this.resizeObserver?.disconnect();
    this.unsubscribeFromHighlighting?.();
    // The document's highlights would otherwise keep the lines alive.
    this.codeTokens.clear();
    this.attached = false;
  }

  destroy(): void {
    if (this.destroyed) {
      return;
    }
    this.destroyed = true;
    this.session.endComposition();
    this.pendingNativeEdit = null;
    // Deferred commands no-op once destroyed; a deferred `setValue` resolves
    // and returns false, so the import queue behind it does not stall.
    this.runDeferredCommands();

    if (this.attached) {
      this.removeListeners();
    }

    // Leave nothing editable behind. A consumer that owns the node and keeps
    // it would otherwise hand the user a contentEditable with no model
    // underneath, which accepts typing and reports none of it.
    for (const attribute of this.ownedAttributes) {
      this.root.removeAttribute(attribute);
    }
    this.root.classList.remove(ENRM_INPUT_CLASS);
    this.root.replaceChildren();
  }

  get value(): string {
    return this.text;
  }

  getMarkdown(): string {
    return serializeOrPlainText(
      this.text,
      this.formattingStore.allRanges,
      this.blockStore.allRanges
    );
  }

  // The prop path (`defaultValue` and friends): loads the markdown without
  // reporting it back, because the app already has this value. Matches
  // Android, which holds its importing phase across the whole import, and
  // iOS, whose `importMarkdown` emits nothing.
  async importValue(markdown: string): Promise<void> {
    await this.loadValue(markdown);
  }

  focus(): void {
    if (this.destroyed) {
      return;
    }
    this.root.focus();
  }

  // Writes the attribute, as the constructor does, rather than the
  // `contentEditable` IDL property, so the node reads the same whether set at
  // construction or flipped later. Teardown already owns the name.
  setEditable(editable: boolean): void {
    if (this.destroyed) {
      return;
    }
    this.editable = editable;
    this.root.setAttribute('contenteditable', editable ? 'true' : 'false');
  }

  // Mirrors native's `isOnChangeMarkdownSet` prop. Every edit would otherwise
  // serialize the whole document, and a wrapper that forwards the event
  // through a stable closure cannot be told apart from a real listener by
  // inspecting the callback.
  setMarkdownEmitEnabled(enabled: boolean): void {
    this.markdownEmitEnabled = enabled;
    // Whatever was emitted before the gap says nothing about what the
    // listener last saw.
    this.lastEmittedMarkdown = null;
  }

  // In the root's content coordinates (padding box plus scroll offset), as
  // the natives report it. Reads the DOM caret, since the model selection
  // trails it until the queued `selectionchange` fires.
  caretRect(): CaretRect | null {
    const domSelection = this.readDomSelection();
    const offset = domSelection?.selection.start ?? this.selection.start;
    const box = this.caretBoxAtOffset(offset);
    if (box === null) {
      return null;
    }
    const rootRect = this.root.getBoundingClientRect();
    return {
      x: box.left - rootRect.left - this.root.clientLeft + this.root.scrollLeft,
      y: box.top - rootRect.top - this.root.clientTop + this.root.scrollTop,
      // Nothing laid out (a detached editor) has no caret to give a width.
      width: isZeroBox(box) ? 0 : caretWidth(this.root.ownerDocument),
      height: box.height,
    };
  }

  // The caret's box in viewport coordinates; all zeros where nothing is laid
  // out.
  private caretBoxAtOffset(offset: number): CaretBox | null {
    const position = this.mapper.domPositionFromModelOffset(offset);
    if (position === null) {
      return null;
    }
    return caretBoxAt(this.root.ownerDocument, position);
  }

  blur(): void {
    if (this.destroyed) {
      return;
    }
    this.root.blur();
  }

  // The imperative command path: loads the markdown and then reports it, the
  // way iOS's `setValue:` command re-emits once the import returns. Keeping
  // the two apart matters at the wrapper, where one `setValue` serving both
  // would make mounting with a `defaultValue` fire `onChangeText` with the
  // value the app just supplied.
  async setValue(markdown: string): Promise<void> {
    if (await this.loadValue(markdown)) {
      this.emitTextEdited();
    }
  }

  // Inert for the whole asynchronous parse, not just the synchronous model
  // write after it, as native's import owns its whole body: a keystroke typed
  // meanwhile would be silently overwritten by the value landing afterwards.
  private async parseInert(markdown: string): Promise<ParseResult> {
    this.pendingImports++;
    try {
      return await parseToPlainTextAndRanges(markdown);
    } finally {
      this.pendingImports--;
    }
  }

  // Returns whether the import was applied: a second import started while
  // this one was parsing supersedes it, and so does teardown.
  private async loadValue(markdown: string): Promise<boolean> {
    const generation = ++this.importGeneration;
    const parsed = await this.parseInert(markdown);
    if (this.destroyed || generation !== this.importGeneration) {
      return false;
    }
    // Rewriting every node under a running IME would hand its leftovers to a
    // read-back that diffs them against the new model.
    if (this.session.isComposing) {
      await new Promise<void>((resolve) =>
        this.deferredUntilCompositionEnd.push(resolve)
      );
      if (this.destroyed || generation !== this.importGeneration) {
        return false;
      }
    }

    const { plainText, formattingRanges, blockRanges } = parsed;
    this.settleNativeEdit();
    this.session.scoped('importing', () => {
      this.text = plainText;
      this.formattingStore.setRanges(formattingRanges);
      this.blockStore.setRanges(blockRanges);
      this.projector.invalidate();
      this.selection = { start: plainText.length, end: plainText.length };
      this.selectionBackward = false;
      this.checkboxPressLineStart = null;
      // A new value is a new document, as native's `setText` makes it.
      this.history.clear();
    });
    // A style toggled at the caret before the load belongs to the old
    // document; the next keystroke takes what the new caret sits next to.
    this.typing.resetForSelectionChange(this.selection);
    this.render();
    this.emitHistoryState();
    return true;
  }

  // Clamps the way iOS does - into the buffer, then `end` up to `start`, so a
  // reversed range collapses rather than flipping - and additionally snaps off
  // the seam inside a surrogate pair, which UIKit does for us there but which
  // nothing here would catch before the next edit split the pair.
  // Links are atomic, as on both natives.
  setSelection(start: number, end: number): void {
    if (this.destroyed) {
      return;
    }
    this.settleNativeEdit();
    if (this.deferWhileComposing(() => this.setSelection(start, end))) {
      return;
    }
    const max = this.text.length;
    const clampedStart = clamp(toOffset(start), 0, max);
    const snapped = {
      start: codePointBoundaryAtOrBefore(this.text, clampedStart),
      end: codePointBoundaryAtOrBefore(
        this.text,
        clamp(toOffset(end), clampedStart, max)
      ),
    };
    this.selection =
      this.formattingStore.selectionAdjustedForAtomicLinks(
        snapped.start,
        snapped.end
      ) ?? snapped;
    this.selectionBackward = false;
    // Nothing in the model changed, so only the DOM selection moves.
    this.session.scoped('formatting', () => this.writeSelectionToDom());
    this.resetTypingAfterSelectionMove();
    this.emitSelectionMoved();
  }

  indentList(): void {
    this.command(() => this.changeListDepthBy(1));
  }

  outdentList(): void {
    this.command(() => this.changeListDepthBy(-1));
  }

  toggleUnorderedList(): void {
    this.command(() => this.toggleListType('unordered-list-item'));
  }

  toggleOrderedList(): void {
    this.command(() => this.toggleListType('ordered-list-item'));
  }

  toggleBlockquote(): void {
    this.command(() => this.toggleBlock('blockquote', 0));
  }

  toggleAdmonition(type: AdmonitionType): void {
    this.command(() => this.toggleBlock('admonition', admonitionLevelOf(type)));
  }

  toggleCodeBlock(): void {
    this.command(() => this.toggleBlock('code-block', 0));
  }

  setCodeBlockLanguage(language: string): void {
    this.command(() =>
      this.editBlocks(() =>
        this.blockCoordinator.setCodeBlockLanguage(
          language,
          this.selection,
          this.text
        )
      )
    );
  }

  toggleTaskList(): void {
    this.command(() => this.toggleListType('task-list-item'));
  }

  toggleTaskListItemChecked(): void {
    this.command(() => this.toggleTaskItemsChecked(this.selection));
  }

  // Below the line with the caret, or in its place when that line is an
  // empty paragraph. The first row is the header.
  insertTable(rows: number, columns: number): void {
    this.command(() => {
      const { start } = this.selection;
      if (this.tableAt(start) !== null) {
        return;
      }
      const rowCount = clamp(Math.trunc(rows) || 1, 1, MAX_TABLE_SIZE);
      const columnCount = clamp(Math.trunc(columns) || 1, 1, MAX_TABLE_SIZE);
      const line = lineAtPosition(start, this.text);
      const replacesLine =
        this.isEmptyParagraph(line) && !this.isTableRowAt(line.start - 1);
      const rowText = emptyRowText(columnCount);
      const tableText = new Array<string>(rowCount).fill(rowText).join('\n');
      const insertedText =
        (replacesLine ? '' : '\n') +
        tableText +
        (this.isTableRowAt(line.end + 1) ? '\n' : '');
      const first = replacesLine ? line.start : line.end + 1;
      const alignments = alignmentsForColumns('', columnCount);
      this.changeTable(
        insertedText.length === 0
          ? []
          : [{ editStart: line.end, deletedText: '', insertedText }],
        (blocks) => {
          for (let row = 0; row < rowCount; row++) {
            const rowStart = first + row * (rowText.length + 1);
            blocks.setBlock('table-row', 0, rowStart, rowStart, alignments);
          }
          return first;
        }
      );
    });
  }

  insertTableRow(): void {
    this.tableCommand((table) => this.addTableRowBelow(table));
  }

  insertTableColumn(): void {
    this.tableCommand((table) => {
      const column = table.cell.index;
      const first = table.rows[0]!.start;
      const edits: TextEdit[] = [];
      for (let index = table.rows.length - 1; index >= 0; index--) {
        const row = table.rows[index]!;
        const cell = cellByIndex(this.text, row, column);
        edits.push({
          editStart: cell?.end ?? row.end,
          deletedText: '',
          insertedText: TABLE_CELL_SEPARATOR.repeat(
            cell === null
              ? column + 2 - cellCount(this.text, row.start, row.end)
              : 1
          ),
        });
      }
      const alignments =
        table.alignments.slice(0, column + 1) +
        alignmentCode('none') +
        table.alignments.slice(column + 1);
      this.changeTable(edits, (blocks) => {
        const rows = this.tableAt(first)?.rows ?? [];
        this.writeAlignments(blocks, rows, alignments);
        return this.caretInRow(rows[table.rowIndex], column + 1, first);
      });
    });
  }

  removeTableRow(): void {
    this.tableCommand((table) => {
      if (table.rows.length === 1) {
        this.removeTable(table);
      } else {
        this.removeTableRowAt(table, table.rowIndex, table.cell.index);
      }
    });
  }

  removeTableColumn(): void {
    this.tableCommand((table) => {
      if (table.columns === 1) {
        this.removeTable(table);
        return;
      }
      const column = table.cell.index;
      const first = table.rows[0]!.start;
      const edits: TextEdit[] = [];
      for (let index = table.rows.length - 1; index >= 0; index--) {
        const row = table.rows[index]!;
        const cell = cellByIndex(this.text, row, column);
        if (cell === null) {
          continue;
        }
        const cells = cellCount(this.text, row.start, row.end);
        const from =
          cells > 1 && column === cells - 1 ? cell.start - 1 : cell.start;
        const to = cells > 1 && column < cells - 1 ? cell.end + 1 : cell.end;
        edits.push(...this.deletionOf(from, to));
      }
      const alignments =
        table.alignments.slice(0, column) + table.alignments.slice(column + 1);
      this.changeTable(edits, (blocks) => {
        const rows = this.tableAt(first)?.rows ?? [];
        this.writeAlignments(blocks, rows, alignments);
        return this.caretInRow(rows[table.rowIndex], column, first);
      });
    });
  }

  setTableColumnAlignment(alignment: TableAlignment): void {
    this.tableCommand((table) => {
      const column = table.cell.index;
      const code = alignmentCode(alignment);
      if (table.alignments[column] === code) {
        return;
      }
      const alignments =
        table.alignments.slice(0, column) +
        code +
        table.alignments.slice(column + 1);
      this.editBlocks(() => {
        this.blockStore.edit(this.text, (blocks) =>
          this.writeAlignments(blocks, table.rows, alignments)
        );
        return true;
      });
    });
  }

  toggleBold(): void {
    this.toggleInlineStyle('strong');
  }

  toggleItalic(): void {
    this.toggleInlineStyle('em');
  }

  toggleUnderline(): void {
    this.toggleInlineStyle('underline');
  }

  toggleStrikethrough(): void {
    this.toggleInlineStyle('strikethrough');
  }

  toggleSpoiler(): void {
    this.toggleInlineStyle('spoiler');
  }

  toggleHeading(level: number): void {
    this.command(() => {
      if (this.isInTableRowsOnly()) {
        return;
      }
      this.editBlocks(() =>
        this.blockCoordinator.toggleHeading(level, this.selection, this.text)
      );
    });
  }

  undo(): void {
    this.command(() => {
      const step = this.history.undo(this.captureSnapshot);
      if (step !== null) {
        this.restore(step.edits, 'undo', step.target);
      }
    });
  }

  redo(): void {
    this.command(() => {
      const step = this.history.redo();
      if (step !== null) {
        this.restore(step.edits, 'redo', step.target);
      }
    });
  }

  // Mid-composition a command would rewrite the nodes under the IME, so it
  // waits for the composition to end. After teardown it does nothing: the
  // node may still belong to the consumer, and nothing may write into it.
  private command(run: () => void): void {
    if (this.destroyed) {
      return;
    }
    this.settleNativeEdit();
    if (!this.deferWhileComposing(run)) {
      run();
    }
  }

  private deferWhileComposing(run: () => void): boolean {
    if (!this.session.isComposing) {
      return false;
    }
    this.deferredUntilCompositionEnd.push(() => {
      if (!this.destroyed) {
        run();
      }
    });
    return true;
  }

  private runDeferredCommands(): void {
    const deferred = this.deferredUntilCompositionEnd;
    this.deferredUntilCompositionEnd = [];
    for (const run of deferred) {
      if (this.session.isComposing) {
        // A new composition began from inside one of them; the rest wait.
        this.deferredUntilCompositionEnd.push(run);
        continue;
      }
      run();
    }
  }

  private readonly handleBeforeInput = (event: InputEvent): void => {
    if (!this.editable) {
      event.preventDefault();
      return;
    }
    // The browser owns the DOM during a composition and `beforeinput` for
    // `insertCompositionText` is not cancelable in every engine, so the model
    // stays out of the way and reads the result back on `compositionend`.
    if (event.isComposing || this.session.isComposing) {
      return;
    }
    this.settleNativeEdit();
    // An import is parsing: the value the app asked for is about to replace
    // everything, so an edit now would be overwritten anyway.
    if (this.pendingImports === 0 && this.letBrowserEdit(event)) {
      return;
    }
    // Default-deny: unhandled input types become no-ops, never native edits.
    event.preventDefault();
    if (this.pendingImports > 0) {
      return;
    }
    this.syncSelectionFromDom();

    switch (event.inputType) {
      // Corrections address their own word, and Safari can send either type.
      case 'insertText':
      case 'insertReplacementText':
        this.replaceTargetRange(event, insertedTextOf(event));
        break;
      // The model owns history, whoever wrote the DOM: the browser's own
      // stack holds the native-edit fast path's keystrokes and nothing else,
      // so replaying it would drift from the model.
      case 'historyUndo':
      case 'historyRedo':
        this.historyInput(event.inputType);
        break;
      case 'insertParagraph':
      case 'insertLineBreak':
        this.insertNewline();
        break;
      // The browser's own formatting commands - a menu, iOS's B/I/U bar, a
      // shortcut the keydown handler did not take - run the model's toggles.
      case 'formatBold':
        this.toggleBold();
        break;
      case 'formatItalic':
        this.toggleItalic();
        break;
      case 'formatUnderline':
        this.toggleUnderline();
        break;
      case 'formatStrikeThrough':
        this.toggleStrikethrough();
        break;
      // Deletes prefer the platform's target range: word and visual-line
      // bounds depend on locale and layout. The scanners are the fallback.
      case 'deleteContentBackward':
        this.deleteBackwardTo(
          event,
          this.selection.start -
            graphemeLengthBefore(this.text, this.selection.start),
          'deleting'
        );
        break;
      case 'deleteContentForward':
        this.deleteForwardTo(
          event,
          this.selection.end +
            graphemeLengthAfter(this.text, this.selection.end),
          'deleting'
        );
        break;
      case 'deleteWordBackward':
        this.deleteBackwardTo(
          event,
          wordStartBefore(this.text, this.selection.start)
        );
        break;
      case 'deleteWordForward':
        this.deleteForwardTo(
          event,
          wordEndAfter(this.text, this.selection.end)
        );
        break;
      case 'deleteSoftLineBackward':
      case 'deleteHardLineBackward':
        this.deleteBackwardTo(
          event,
          lineStartBefore(this.text, this.selection.start)
        );
        break;
      case 'deleteSoftLineForward':
      case 'deleteHardLineForward':
        this.deleteForwardTo(
          event,
          lineEndAfter(this.text, this.selection.end)
        );
        break;
      // A paste or cut normally arrives as a ClipboardEvent, which
      // `handlePaste` / `handleCut` take and cancel, so these never follow.
      // With ClipboardEvents switched off (`dom.event.clipboardevents.enabled`
      // in hardened Firefox) they are all there is.
      case 'insertFromPaste':
        if (!this.clipboardEventHandled) {
          this.pasteFrom(event.dataTransfer);
        }
        break;
      case 'deleteByCut':
        if (!this.clipboardEventHandled) {
          this.replaceTargetRange(event, '');
        }
        break;
      // Still deliberately denied: `insertFromDrop`, which needs a
      // caret-from-point mapping to know where the drop landed. Denying it
      // is inert rather than wrong.
      default:
        break;
    }
  };

  private historyInput(inputType: 'historyUndo' | 'historyRedo'): void {
    if (this.historyInputPending) {
      return;
    }
    this.historyInputPending = true;
    setTimeout(() => {
      this.historyInputPending = false;
    }, 0);
    if (inputType === 'historyUndo') {
      this.undo();
    } else {
      this.redo();
    }
  }

  // Applies the edit to the model and lets the browser write the DOM when
  // that matches what a render would (see `NativeEdit`). False when the edit
  // is not a candidate; a candidate whose runs differ is cancelled and
  // rendered here.
  private letBrowserEdit(event: InputEvent): boolean {
    if (this.renderer.hasDirtyLines) {
      return false;
    }
    const edit = planNativeEdit(event, {
      root: this.root,
      isLine: this.isRenderedLine,
      modelOffsetFromDom: (node, offset) =>
        this.mapper.modelOffsetFromDom(node, offset),
    });
    if (edit === null) {
      return false;
    }
    const { editStart, deletedText, insertedText } = edit;
    // A Backspace into a link deletes all of it, which is the model's edit
    // to make.
    if (
      deletedText.length > 0 &&
      this.formattingStore.isStyleActiveInRange(
        'link',
        editStart,
        editStart + deletedText.length
      )
    ) {
      return false;
    }
    this.syncSelectionFromDom();
    this.applyModelEdit(edit, insertedText.length > 0 ? 'typing' : 'deleting');
    const line = lineAtPosition(editStart, this.text);
    const runs = computeStyleRuns(
      this.formattingStore.allRanges,
      line.start,
      line.end
    );
    if (!spansMatchRuns(edit, runs, this.text.slice(line.start, line.end))) {
      event.preventDefault();
      this.renderEdit();
      return true;
    }
    this.pendingNativeEdit = { edit, runCount: runs.length };
    // `input` follows within the same task; the timer is for an engine that
    // lets the event through and then performs nothing.
    setTimeout(() => this.settleNativeEdit(), 0);
    return true;
  }

  // Once the browser has made a native edit: a no-op render if it landed as
  // planned, otherwise its line is rewritten from the model.
  private settleNativeEdit(): void {
    const pending = this.pendingNativeEdit;
    if (pending === null || this.destroyed) {
      return;
    }
    this.pendingNativeEdit = null;
    if (
      !nativeEditLanded(pending.edit, this.isRenderedLine, pending.runCount)
    ) {
      const index = this.renderer.indexOfLine(pending.edit.line);
      if (index === -1) {
        this.renderer.invalidate();
      } else {
        this.renderer.markLinesDirty(index, index);
      }
    }
    this.render();
    this.emitTextEdited();
  }

  private readonly isRenderedLine = (node: Node): boolean =>
    this.renderer.indexOfLine(node) !== -1;

  private syncSelectionFromDom(): void {
    const mapped = this.readDomSelection();
    if (mapped !== null) {
      this.selection = mapped.selection;
      this.selectionBackward = mapped.backward;
    }
  }

  // The DOM selection in model offsets, snapped off surrogate seams like
  // `setSelection`'s arguments.
  private readDomSelection(): {
    selection: RangeBounds;
    backward: boolean;
  } | null {
    const domSelection = this.root.ownerDocument.getSelection();
    if (domSelection === null) {
      return null;
    }
    const points = this.mapper.modelSelectionFromDom(domSelection);
    if (points === null) {
      return null;
    }
    const anchor = this.snapToModel(points.anchor);
    const focus = this.snapToModel(points.focus);
    return {
      selection: {
        start: Math.min(anchor, focus),
        end: Math.max(anchor, focus),
      },
      backward: focus < anchor,
    };
  }

  private snapToModel(offset: number): number {
    return codePointBoundaryAtOrBefore(
      this.text,
      clamp(offset, 0, this.text.length)
    );
  }

  // Tab never reaches beforeinput (the browser moves focus). The history
  // shortcuts do as `historyUndo`/`historyRedo`, but not cancelably in every
  // engine, so they are taken here before the browser undoes anything itself.
  // On a list line Tab / Shift+Tab change the depth and in a table they move
  // between cells; elsewhere Tab types a tab character, and Shift+Tab is left
  // to the browser, so focus can always move backwards out of the editor. A
  // modified Tab (Ctrl/Cmd/Alt) is never taken.
  private handleTab(event: KeyboardEvent): void {
    if (
      event.defaultPrevented ||
      event.ctrlKey ||
      event.metaKey ||
      event.altKey
    ) {
      return;
    }
    this.settleNativeEdit();
    this.syncSelectionFromDom();
    const table = this.tableAt(this.selection.start);
    if (table !== null) {
      // From the first cell Shift+Tab is the browser's, so focus can leave.
      if (event.shiftKey && table.rowIndex === 0 && table.cell.index === 0) {
        return;
      }
      event.preventDefault();
      if (this.pendingImports === 0) {
        this.command(() => this.moveInTable(event.shiftKey ? -1 : 1, false));
      }
      return;
    }
    const onList = isListItem(
      this.blockStore.blockAt(this.selection.start, this.text)
    );
    if (!onList && event.shiftKey) {
      return;
    }
    event.preventDefault();
    if (this.pendingImports > 0) {
      return;
    }
    if (!onList) {
      this.command(() => this.replaceSelection('\t'));
    } else if (event.shiftKey) {
      this.outdentList();
    } else {
      this.indentList();
    }
  }

  // The arrow keys are the browser's, except where a table is involved: its
  // rows lay out as a table without a table element around them, which no
  // engine walks well. Firefox does not step back into one at all, and the
  // others take Up and Down through the cells in reading order. Left and
  // Right across a cell or row edge, and Up and Down from or into a row, are
  // moved here instead.
  private handleArrow(event: KeyboardEvent): void {
    if (
      event.defaultPrevented ||
      event.ctrlKey ||
      event.metaKey ||
      event.altKey ||
      this.pendingImports > 0 ||
      !this.hasTableRows()
    ) {
      return;
    }
    this.settleNativeEdit();
    this.syncSelectionFromDom();
    const { start, end } = this.selection;
    if (start !== end && !event.shiftKey) {
      return;
    }
    const focus = this.selectionBackward ? start : end;
    const target =
      event.key === 'ArrowLeft' || event.key === 'ArrowRight'
        ? this.horizontalTableStep(focus, event.key === 'ArrowRight')
        : event.key === 'ArrowUp' || event.key === 'ArrowDown'
          ? this.verticalTableStep(focus, event.key === 'ArrowDown')
          : null;
    if (target === null) {
      return;
    }
    event.preventDefault();
    this.moveFocusTo(target, event.shiftKey);
  }

  // Backspace at the start of a table cell and Delete at its end, taken on
  // the key: WebKit raises no `beforeinput` for a deletion it would not
  // perform itself, and it performs none across cells.
  private handleDeleteKeyInTable(event: KeyboardEvent): void {
    if (
      event.defaultPrevented ||
      this.pendingImports > 0 ||
      !this.hasTableRows()
    ) {
      return;
    }
    this.settleNativeEdit();
    this.syncSelectionFromDom();
    const { start, end } = this.selection;
    const table = start === end ? this.tableAt(start) : null;
    if (table === null) {
      return;
    }
    if (event.key === 'Backspace' && start === table.cell.start) {
      event.preventDefault();
      this.command(() => {
        const current = this.tableAt(this.selection.start);
        if (current !== null) {
          this.leaveCellBackward(current);
        }
      });
    } else if (event.key === 'Delete' && start === table.cell.end) {
      event.preventDefault();
    }
  }

  // Whether deleting the line break before (-1) or after (1) `caret` would
  // run a table row and other text, or two tables, together. An empty
  // paragraph with a table on one side only can still be deleted.
  private staysOutOfTable(caret: number, direction: 1 | -1): boolean {
    const line = lineAtPosition(caret, this.text);
    const atEdge = direction < 0 ? caret === line.start : caret === line.end;
    const beside = caret + direction;
    if (!atEdge || beside < 0 || beside > this.text.length) {
      return false;
    }
    return (
      this.isTableRowAt(beside) &&
      (!this.isEmptyParagraph(line) || this.isTableRowAt(caret - direction))
    );
  }

  private isEmptyParagraph({ start, end }: RangeBounds): boolean {
    return start === end && this.blockStore.blockStartingAt(start) === null;
  }

  private hasTableRows(): boolean {
    return this.blockStore.allRanges.some(isTableRow);
  }

  private isTableRowAt(position: number): boolean {
    return (
      position >= 0 &&
      position <= this.text.length &&
      isTableRow(this.blockStore.blockAt(position, this.text))
    );
  }

  // One position over a cell or line edge with a table row on either side
  // of it; null for any other step.
  private horizontalTableStep(
    focus: number,
    towardsRight: boolean
  ): number | null {
    const line = this.renderer.lineElement(this.mapper.lineIndexAt(focus));
    const forward =
      line === undefined ? towardsRight : towardsRight !== isRightToLeft(line);
    const target = forward ? focus + 1 : focus - 1;
    if (target < 0 || target > this.text.length) {
      return null;
    }
    const crossed = this.text[Math.min(focus, target)];
    if (crossed !== TABLE_CELL_SEPARATOR && crossed !== '\n') {
      return null;
    }
    return this.isTableRowAt(focus) || this.isTableRowAt(target)
      ? target
      : null;
  }

  // The position above or below `focus` when that leaves or enters a table
  // row: in the line there, under the caret. Null when the caret has another
  // line to go to inside its own cell or paragraph, or no table is involved.
  private verticalTableStep(focus: number, down: boolean): number | null {
    const text = this.text;
    const line = lineAtPosition(focus, text);
    if (down ? line.end >= text.length : line.start === 0) {
      return null;
    }
    const targetLine = lineAtPosition(
      down ? line.end + 1 : line.start - 1,
      text
    );
    const fromRow = this.isTableRowAt(focus);
    const toRow = this.isTableRowAt(targetLine.start);
    if (!fromRow && !toRow) {
      return null;
    }
    const caret = this.caretBoxAtOffset(focus);
    const hasLayout = caret !== null && !isZeroBox(caret);
    if (hasLayout && !this.isOnEdgeLine(focus, caret, down)) {
      return null;
    }
    const column = fromRow ? cellAt(text, line, focus).index : 0;
    const fallback = toRow
      ? (cellByIndex(text, targetLine, column) ?? lastCell(text, targetLine))
          .end
      : down
        ? targetLine.start
        : targetLine.end;
    if (!hasLayout) {
      return fallback;
    }
    const element = this.renderer.lineElement(
      this.mapper.lineIndexAt(targetLine.start)
    );
    const under =
      element === undefined
        ? null
        : this.offsetUnder(element, caret.left, down);
    return under !== null &&
      under >= targetLine.start &&
      under <= targetLine.end
      ? under
      : fallback;
  }

  // Whether the caret is on the last (or first) line of text of its table
  // cell, or of its line outside a table.
  private isOnEdgeLine(focus: number, caret: CaretBox, down: boolean): boolean {
    const position = this.mapper.domPositionFromModelOffset(focus);
    const line = this.renderer.lineElement(this.mapper.lineIndexAt(focus));
    if (position === null || line === undefined) {
      return true;
    }
    let container: Element = line;
    for (
      let node: Node | null = position.node;
      node !== null && node !== line;
      node = node.parentNode
    ) {
      if (isTableCell(node)) {
        container = node;
        break;
      }
    }
    const content = contentBox(container);
    return down
      ? content.bottom - (caret.top + caret.height) < content.lineHeight / 2
      : caret.top - content.top < content.lineHeight / 2;
  }

  // The model offset at `x` on the first line of text of `line` (the last
  // when coming up from below); in a table row that is inside the cell under
  // `x`. Null where the browser cannot tell.
  private offsetUnder(
    line: HTMLElement,
    x: number,
    firstLine: boolean
  ): number | null {
    let target: Element = line;
    if (line.dataset.block === 'table-row') {
      const cells = [...line.children].filter(isTableCell);
      const distances = cells.map((cell) => {
        const { left, right } = cell.getBoundingClientRect();
        return Math.max(left - x, x - right, 0);
      });
      const hit = cells[distances.indexOf(Math.min(...distances))];
      if (hit === undefined) {
        return null;
      }
      target = hit;
    }
    const content = contentBox(target);
    const point = positionFromPoint(
      this.root.ownerDocument,
      clamp(x, content.left + 1, content.right - 1),
      firstLine
        ? content.top + content.lineHeight / 2
        : content.bottom - content.lineHeight / 2
    );
    return point === null
      ? null
      : this.mapper.modelOffsetFromDom(point.node, point.offset);
  }

  private moveFocusTo(offset: number, extend: boolean): void {
    if (!extend) {
      this.moveCaretTo(offset);
      return;
    }
    const anchor = this.selectionBackward
      ? this.selection.end
      : this.selection.start;
    this.selection = {
      start: Math.min(anchor, offset),
      end: Math.max(anchor, offset),
    };
    this.selectionBackward = offset < anchor;
    this.session.scoped('formatting', () => this.writeSelectionToDom());
    this.resetTypingAfterSelectionMove();
    this.emitSelectionMoved();
  }

  private readonly handleKeyDown = (event: KeyboardEvent): void => {
    if (!this.editable || event.isComposing || this.session.isComposing) {
      return;
    }
    if (event.key === 'Tab') {
      this.handleTab(event);
      return;
    }
    if (event.key.startsWith('Arrow')) {
      this.handleArrow(event);
      return;
    }
    if (event.key === 'Backspace' || event.key === 'Delete') {
      this.handleDeleteKeyInTable(event);
      return;
    }
    const apple = isApplePlatform(
      this.root.ownerDocument.defaultView?.navigator ?? null
    );
    const shortcut =
      historyShortcut(event, apple) ?? formatShortcut(event, apple);
    if (shortcut === null) {
      return;
    }
    event.preventDefault();
    if (this.pendingImports > 0) {
      return;
    }
    switch (shortcut) {
      case 'undo':
        this.undo();
        break;
      case 'redo':
        this.redo();
        break;
      case 'bold':
        this.toggleBold();
        break;
      case 'italic':
        this.toggleItalic();
        break;
      case 'underline':
        this.toggleUnderline();
        break;
    }
  };

  private readonly handleCompositionStart = (): void => {
    this.settleNativeEdit();
    if (this.pendingImports === 0) {
      this.syncSelectionFromDom();
    }
    this.session.beginComposition();
    // A composition is an undo step of its own.
    this.history.breakGroup();
    // Rewrite the IME's lines when it ends, even if the text matches.
    this.renderer.markLinesDirty(
      this.mapper.lineIndexAt(this.selection.start),
      this.mapper.lineIndexAt(this.selection.end)
    );
    // The placeholder would draw over the composed text.
    this.root.toggleAttribute('data-empty', false);
  };

  private readonly handleCompositionEnd = (): void => {
    this.endComposition();
  };

  private endComposition(): void {
    this.session.endComposition();
    this.recoverComposition('composition');
    this.history.breakGroup();
    this.runDeferredCommands();
  }

  // `input` only reports DOM changes the browser made itself:
  // - a native edit, settled here;
  // - a composition update, followed in the model without rendering so
  //   `value` and `getMarkdown` include the word still being composed (Chrome
  //   Android composes until a space), as Android native does;
  // - an edit that escaped `preventDefault` (Android Chrome, non-cancelable
  //   types, `execCommand`, extensions), read back like a composition.
  private readonly handleInput = (event: Event): void => {
    if (this.destroyed) {
      return;
    }
    const composing =
      (event as InputEvent).isComposing || this.session.isComposing;
    if (!composing && this.pendingNativeEdit !== null) {
      this.settleNativeEdit();
      return;
    }
    if (composing) {
      if (this.editable && this.pendingImports === 0) {
        this.readBackFromDom({ render: false, kind: 'composition' });
      }
      return;
    }
    this.renderer.markLinesDirty(
      this.mapper.lineIndexAt(this.selection.start),
      this.mapper.lineIndexAt(this.selection.end)
    );
    if (this.pendingImports > 0) {
      // The import is about to replace everything; put the model back.
      this.renderer.invalidate();
      this.render();
      return;
    }
    this.recoverComposition('other');
  };

  private readonly handlePointerDown = (event: PointerEvent): void => {
    this.checkboxPressLineStart = this.checkboxLineStartAt(event);
    if (this.checkboxPressLineStart !== null) {
      event.preventDefault();
      this.pointerSelecting = false;
      this.checkboxPressed = true;
      return;
    }
    this.pointerSelecting = event.isPrimary && event.button === 0;
  };

  private readonly handleMouseDown = (event: MouseEvent): void => {
    if (this.checkboxLineStartAt(event) !== null) {
      event.preventDefault();
    }
  };

  private readonly handleClick = (event: MouseEvent): void => {
    const pressed = this.checkboxPressLineStart;
    this.checkboxPressLineStart = null;
    const lineStart = this.checkboxLineStartAt(event);
    if (lineStart !== null) {
      if (lineStart === pressed) {
        this.command(() =>
          this.toggleTaskItemsChecked({ start: lineStart, end: lineStart })
        );
      }
      return;
    }
    const image = event.target as Node | null;
    if (
      !this.editable ||
      event.detail !== 1 ||
      event.shiftKey ||
      image === null ||
      !isImageRun(image)
    ) {
      return;
    }
    const before = this.mapper.modelOffsetFromDom(image, 0);
    if (before === null) {
      return;
    }
    const box = image.getBoundingClientRect();
    const pastMiddle = event.clientX > box.left + box.width / 2;
    const caret = pastMiddle !== isRightToLeft(image) ? before + 1 : before;
    if (!this.hasFocus()) {
      this.root.focus();
    }
    this.setSelection(caret, caret);
  };

  private checkboxLineStartAt(event: MouseEvent): number | null {
    const line = event.target as HTMLElement | null;
    if (
      !this.editable ||
      this.session.isComposing ||
      this.pendingImports > 0 ||
      event.button !== 0 ||
      line === null
    ) {
      return null;
    }
    const index = this.renderer.indexOfLine(line);
    if (index === -1 || line.dataset.block !== 'task-list-item') {
      return null;
    }
    const box = line.getBoundingClientRect();
    const style = line.ownerDocument.defaultView?.getComputedStyle(line);
    const lineHeight = parseFloat(style?.lineHeight ?? '');
    const firstLineBottom = Number.isNaN(lineHeight)
      ? firstTextRowBottom(line, box)
      : box.top + lineHeight;
    const fromLeadingEdge = isRightToLeft(line)
      ? box.right - event.clientX
      : event.clientX - box.left;
    const slotStart = Number(line.dataset.depth) * LIST_INDENT_PER_DEPTH;
    const textStart =
      parseFloat(style?.paddingInlineStart ?? '') ||
      slotStart + LIST_INDENT_PER_DEPTH;
    const inSlot = fromLeadingEdge >= slotStart && fromLeadingEdge < textStart;
    const onFirstLine =
      event.clientY >= box.top && event.clientY < firstLineBottom;
    return inSlot && onFirstLine ? this.renderer.lineStart(index) : null;
  }

  private readonly handlePointerUp = (): void => {
    this.checkboxPressed = false;
    if (!this.pointerSelecting) {
      return;
    }
    this.pointerSelecting = false;
    // The gesture's last selection change came while it was still running
    // and was left unsnapped.
    this.handleSelectionChange();
  };

  private readonly handleFocus = (): void => {
    // The browser places its own caret when a contentEditable takes focus, and
    // `writeSelectionToDom` declines to write while the editor is unfocused.
    // Without this, a `setSelection` issued before the focus would be
    // overwritten by that caret the moment the focus arrived.
    if (this.destroyed) {
      return;
    }
    this.session.scoped('formatting', () => this.writeSelectionToDom());
    // As natives emit on every selection callback, deduplicated: focusing a
    // freshly loaded editor tells a toolbar what the caret sits in.
    this.emitState();
  };

  private readonly handleBlur = (): void => {
    // A composition abandoned by a blur does not always fire
    // `compositionend`, and a latched composition flag makes the editor
    // read-only: every `beforeinput` short-circuits.
    if (this.session.isComposing) {
      this.endComposition();
    }
  };

  // A composition that ends on a read-only editor - `editable` was flipped
  // while the IME held the DOM - must not be read back as an edit, but the
  // nodes the IME left behind still have to go, so the model is rendered over
  // them instead.
  private recoverComposition(kind: EditKind): void {
    if (this.editable) {
      this.readBackFromDom({ kind });
      return;
    }
    this.renderer.invalidate();
    this.render();
  }

  private readonly handleCut = (event: ClipboardEvent): void => {
    // The UA writes the clipboard and then performs the deletion, whose
    // `beforeinput` arrives as `deleteByCut` and gets cancelled. Taking over
    // both halves is what stops a cut from copying the text and leaving it
    // in place. On a read-only editor both halves stay cancelled, the way
    // iOS and Android drop Cut from the menu and leave Copy, which is not
    // intercepted here at all.
    event.preventDefault();
    if (!this.editable || this.session.isComposing || this.pendingImports > 0) {
      return;
    }
    this.settleNativeEdit();
    this.syncSelectionFromDom();
    const { start, end } = this.selection;
    if (start === end) {
      return;
    }
    if (event.clipboardData) {
      this.writeClipboard(event.clipboardData, start, end);
    }
    this.markClipboardEventHandled();
    this.applyEdit({
      editStart: start,
      deletedText: this.text.slice(start, end),
      insertedText: '',
    });
  };

  // The browser would copy the rendered text only. Like both natives, the
  // clipboard also gets the selection as markdown, which a paste into this
  // editor (or any editor reading `text/markdown`) brings back formatted.
  private readonly handleCopy = (event: ClipboardEvent): void => {
    if (this.session.isComposing || event.clipboardData === null) {
      return;
    }
    this.settleNativeEdit();
    this.syncSelectionFromDom();
    const { start, end } = this.selection;
    if (start === end) {
      return;
    }
    event.preventDefault();
    this.writeClipboard(event.clipboardData, start, end);
  };

  private writeClipboard(data: DataTransfer, start: number, end: number): void {
    data.setData('text/plain', this.plainTextWithAlts(start, end));
    data.setData(MARKDOWN_MIME_TYPE, this.serializeRange(start, end));
  }

  private plainTextWithAlts(start: number, end: number): string {
    let text = '';
    let from = start;
    for (const range of this.formattingStore.allRanges) {
      if (range.type === 'image' && range.start >= from && range.end <= end) {
        text += this.text.slice(from, range.start) + (range.alt ?? '');
        from = range.end;
      }
    }
    return text + this.text.slice(from, end);
  }

  // The markdown of [start, end): ranges and blocks clipped to it, as iOS's
  // `serializeSelectedRange` does, so a selection starting inside a heading
  // still copies as a heading.
  private serializeRange(start: number, end: number): string {
    const clip = <T extends { start: number; end: number }>(range: T) =>
      (range.start < start && range.end <= start) || range.start >= end
        ? []
        : [
            {
              ...range,
              start: Math.max(range.start, start) - start,
              end: Math.min(range.end, end) - start,
            },
          ];
    const isPartOfCodeLine = (block: BlockRange) =>
      block.type === 'code-block' &&
      start >= block.start &&
      end <= block.end &&
      end - start < block.end - block.start;
    // Part of a table row copies as its text, not as a row of its own.
    const clipRow = (row: BlockRange) =>
      start <= row.start &&
      end >= row.end &&
      (row.start < end || end === this.text.length)
        ? [{ ...row, start: row.start - start, end: row.end - start }]
        : [];
    return serializeOrPlainText(
      this.text.slice(start, end),
      this.formattingStore.allRanges.flatMap(clip),
      this.blockStore.allRanges
        .filter((block) => !isPartOfCodeLine(block))
        .flatMap((block) => (isTableRow(block) ? clipRow(block) : clip(block)))
    );
  }

  // A handled cut or paste is cancelled, so its `beforeinput` should never
  // follow; if an engine raises one anyway, it must not apply the edit twice.
  private clipboardEventHandled = false;

  private markClipboardEventHandled(): void {
    this.clipboardEventHandled = true;
    setTimeout(() => {
      this.clipboardEventHandled = false;
    }, 0);
  }

  private readonly handlePaste = (event: ClipboardEvent): void => {
    event.preventDefault();
    if (!this.editable || this.session.isComposing || this.pendingImports > 0) {
      return;
    }
    this.settleNativeEdit();
    this.markClipboardEventHandled();
    this.syncSelectionFromDom();
    this.pasteFrom(event.clipboardData);
  };

  // The markdown flavor this editor (or another one) wrote, else the plain
  // text - which is parsed as markdown too, as both natives do, so pasted
  // "- item" or "**bold**" arrives formatted.
  private pasteFrom(data: DataTransfer | null): void {
    const pasted =
      (this.isCodeLineAt(this.selection.start)
        ? ''
        : data?.getData(MARKDOWN_MIME_TYPE)) ||
      data?.getData('text/plain') ||
      '';
    if (pasted.length > 0) {
      this.insertText(pasted).catch(reportPasteError);
    }
  }

  private readonly handleSelectionChange = (): void => {
    // This guard only catches a side effect delivered on the same stack as
    // the write. `selectionchange` is queued on the user interaction task
    // source instead, so by delivery time the render's scope has exited and
    // the phase is back to idle. What actually swallows the echo of our own
    // render is the offset comparison at the end: the mapper's round trip is
    // lossless, so a caret we just restored maps back to the offset already
    // held. Do not drop it as redundant.
    if (
      this.session.shouldSuppressSelectionSideEffects ||
      this.session.isComposing ||
      this.destroyed
    ) {
      return;
    }
    // A render dirties any selection inside the nodes it rewrites (replacing a
    // text node's data collapses the live ranges within it), and
    // `writeSelectionToDom` only puts it back while the editor has focus.
    // Without this, that unrestored selection arrives here and reports a
    // change for a document the user never touched.
    if (!this.hasFocus()) {
      return;
    }
    if (this.checkboxPressed) {
      this.session.scoped('formatting', () => this.writeSelectionToDom());
      return;
    }
    this.settleNativeEdit();
    const domSelection = this.root.ownerDocument.getSelection();
    const read = this.readDomSelection();
    if (domSelection === null || read === null) {
      return;
    }
    // Links are atomic, as on both natives. A drag in progress is left alone;
    // `handlePointerUp` snaps it once it ends.
    const previous = this.selection;
    const atomic = this.pointerSelecting
      ? null
      : this.formattingStore.selectionAdjustedForAtomicLinks(
          read.selection.start,
          read.selection.end,
          previous.start === previous.end ? previous.start : null
        );
    const mapped = atomic ?? read.selection;
    if (
      mapped.start === this.selection.start &&
      mapped.end === this.selection.end
    ) {
      this.selectionBackward = read.backward;
      // Compared in model offsets, not nodes: the echo of our own write
      // points into nodes a render replaced. An empty line maps a stretched
      // highlight to one offset (see `isCaret`), so the DOM may still need
      // the write.
      if (
        atomic !== null ||
        isCaret(domSelection) !== (mapped.start === mapped.end)
      ) {
        this.session.scoped('formatting', () => this.writeSelectionToDom());
      }
      // The caret did not move, but a load does not report state (natives
      // emit nothing for a `defaultValue`), so the first click in the editor
      // is where a toolbar learns about the line it lands on. Deduplicated.
      this.emitState();
      return;
    }
    this.selection = mapped;
    this.selectionBackward = read.backward;
    if (atomic !== null) {
      this.session.scoped('formatting', () => this.writeSelectionToDom());
    }
    this.resetTypingAfterSelectionMove();
    this.emitSelectionMoved();
  };

  // Echoes of our own caret writes are swallowed by the offset comparison
  // above, so no grace window is needed (iOS keeps 100 ms).
  private resetTypingAfterSelectionMove(): void {
    this.typing.resetForSelectionChange(this.selection);
    // Typing somewhere else is a new undo step.
    this.history.breakGroup();
  }

  // The browser owns the DOM through a composition, so the composed text
  // lands without the model seeing it; this diffs the rendered text against
  // the model and applies the one edit the composition made.
  //
  // Without this the two diverge permanently - the composed text stays on
  // screen while `value` and `onChangeText` omit it, so the user saves and
  // their text is not there - and whatever nodes the IME left behind go on
  // confusing the selection mapping. The scope is wider than CJK: macOS dead
  // keys, iOS Safari autocorrect and GBoard suggestions all compose.
  //
  // The diff is anchored on the DOM caret (see `diffEdit`). `render: false`
  // is the mid-composition update, while the DOM still belongs to the IME.
  private readBackFromDom({
    render = true,
    kind,
  }: {
    render?: boolean;
    kind: EditKind;
  }): void {
    if (this.destroyed) {
      return;
    }
    const domSelection = this.root.ownerDocument.getSelection();
    const focus =
      domSelection?.focusNode != null &&
      this.root.contains(domSelection.focusNode)
        ? { node: domSelection.focusNode, offset: domSelection.focusOffset }
        : null;
    const { text: domText, caret } = readTextFromDom(this.root, focus);
    if (domText === this.text) {
      // The IME's lines were marked dirty, so this still rewrites them.
      if (render) {
        this.render();
      }
      return;
    }
    const edit = diffEdit(this.text, domText, caret);
    // A lone line break the browser inserted itself (an edit that escaped
    // `beforeinput`) is Enter as well: on an empty list item or quote line it
    // exits the block. The model keeps its text, so the line the browser added
    // is only in the DOM, and the renderer rebuilds over it.
    if (
      edit.deletedText.length === 0 &&
      edit.insertedText === '\n' &&
      this.selection.start === this.selection.end &&
      this.isEmptyContinuedBlockAt(this.selection.start)
    ) {
      this.renderer.invalidate();
      this.exitEmptyBlockAt(this.selection.start);
      return;
    }
    this.applyEdit(edit, {
      caret: caret === null ? undefined : caret,
      render,
      kind,
    });
  }

  private insertNewline(): void {
    const { start, end } = this.selection;
    if (this.tableAt(start) !== null) {
      this.moveInTable(1, true);
      return;
    }
    if (start === end && this.exitEmptyBlockAt(start)) {
      return;
    }
    this.replaceSelection('\n');
  }

  private isEmptyContinuedBlockAt(caret: number): boolean {
    const line = lineAtPosition(caret, this.text);
    const block = this.blockStore.blockAt(caret, this.text);
    if (line.start !== line.end || !continuesOnNewline(block)) {
      return false;
    }
    return (
      !isCodeBlock(block) ||
      line.end === this.text.length ||
      !this.isCodeLineAt(line.end + 1)
    );
  }

  private isCodeLineAt(position: number): boolean {
    return isCodeBlock(this.blockStore.blockAt(position, this.text));
  }

  private exitEmptyBlockAt(caret: number): boolean {
    const block = this.blockStore.blockAt(caret, this.text);
    if (!this.isEmptyContinuedBlockAt(caret) || block === null) {
      return false;
    }
    this.toggleBlock(block.type, block.level);
    return true;
  }

  // Backspace at the start of a list item outdents it, or un-lists it at
  // depth 0, and at the start of a quote line it ends the quote, instead of
  // merging with the line above.
  private leaveBlockAtLineStart(caret: number): boolean {
    const line = lineAtPosition(caret, this.text);
    if (caret !== line.start) {
      return false;
    }
    const block = this.blockStore.blockAt(caret, this.text);
    if (isBlockquote(block) || isAdmonition(block)) {
      this.toggleBlock(block.type, block.level);
      return true;
    }
    if (isListItem(block)) {
      this.outdentList();
      return true;
    }
    if (isCodeBlock(block) && (caret === 0 || !this.isCodeLineAt(caret - 1))) {
      this.toggleBlock('code-block', 0);
      return true;
    }
    return false;
  }

  private isInTableRowsOnly(): boolean {
    return this.blockCoordinator.touchesOnlyTableRows(
      this.selection,
      this.text
    );
  }

  private tableCommand(run: (table: TableAtPosition) => void): void {
    this.command(() => {
      const table = this.tableAt(this.selection.start);
      if (table !== null) {
        run(table);
      }
    });
  }

  private tableAt(position: number): TableAtPosition | null {
    const text = this.text;
    const line = lineAtPosition(position, text);
    const block = this.blockStore.blockStartingAt(line.start);
    if (!isTableRow(block)) {
      return null;
    }
    const isRowAt = (lineStart: number) =>
      isTableRow(this.blockStore.blockStartingAt(lineStart));
    const above: RangeBounds[] = [];
    for (let row = line; row.start > 0; ) {
      row = lineAtPosition(row.start - 1, text);
      if (!isRowAt(row.start)) {
        break;
      }
      above.push(row);
    }
    const rows = above.reverse();
    const rowIndex = rows.length;
    rows.push(line);
    for (let row = line; row.end < text.length; ) {
      row = lineAtPosition(row.end + 1, text);
      if (!isRowAt(row.start)) {
        break;
      }
      rows.push(row);
    }
    let columns = 0;
    for (const row of rows) {
      columns = Math.max(columns, cellCount(text, row.start, row.end));
    }
    return {
      rows,
      rowIndex,
      cell: cellAt(text, line, position),
      columns,
      alignments: alignmentsForColumns(block.alignments, columns),
    };
  }

  // Return and Tab go to the next cell and Shift+Tab to the one before,
  // through the rows. Past the last cell they add a row. Return in a last row
  // with nothing in it ends the table there instead, from any of its cells.
  private moveInTable(direction: 1 | -1, endsOnEmptyRow: boolean): void {
    const table = this.tableAt(this.selection.start);
    if (table === null) {
      return;
    }
    if (direction < 0) {
      this.stepBackInTable(table);
      return;
    }
    const { rows, rowIndex, cell } = table;
    const row = rows[rowIndex]!;
    if (
      endsOnEmptyRow &&
      rowIndex === rows.length - 1 &&
      isEmptyRow(this.text, row)
    ) {
      this.leaveEmptyRow(row);
      return;
    }
    const next = cellByIndex(this.text, row, cell.index + 1);
    if (next !== null) {
      this.moveCaretTo(next.end);
      return;
    }
    const below = rows[rowIndex + 1];
    if (below !== undefined) {
      this.moveCaretTo(cellAt(this.text, below, below.start).end);
    } else {
      this.addTableRowBelow(table);
    }
  }

  // Backspace at the start of a cell goes to the end of the cell before it
  // and removes nothing, except a row with nothing in it.
  private leaveCellBackward(table: TableAtPosition): void {
    const { rows, rowIndex, cell } = table;
    const row = rows[rowIndex]!;
    if (cell.index > 0 || !isEmptyRow(this.text, row)) {
      this.stepBackInTable(table);
    } else if (rows.length === 1) {
      this.leaveEmptyRow(row);
    } else {
      this.removeTableRowAt(table, rowIndex - 1, table.columns, rowIndex === 0);
    }
  }

  // To the end of the cell before, through the rows.
  private stepBackInTable({ rows, rowIndex, cell }: TableAtPosition): void {
    if (cell.index > 0) {
      this.moveCaretTo(cell.start - 1);
    } else if (rowIndex > 0) {
      this.moveCaretTo(rows[rowIndex - 1]!.end);
    }
  }

  // The lines of `range` become one empty paragraph.
  private leaveEmptyRow({ start, end }: RangeBounds): void {
    this.changeTable(this.deletionOf(start, end), (blocks) => {
      blocks.removeBlock(start, start);
      return start;
    });
  }

  private deletionOf(from: number, to: number): TextEdit[] {
    return to > from ? [this.deletion(from, to)] : [];
  }

  private addTableRowBelow(table: TableAtPosition): void {
    const row = table.rows[table.rowIndex]!;
    const rowStart = row.end + 1;
    this.changeTable(
      [
        {
          editStart: row.end,
          deletedText: '',
          insertedText: `\n${emptyRowText(table.columns)}`,
        },
      ],
      (blocks) => {
        blocks.setBlock('table-row', 0, rowStart, rowStart, table.alignments);
        return rowStart;
      }
    );
  }

  // Removes the row of the caret. Leaves the caret at the end of cell
  // `caretColumn` of the row that ends up at `caretRow`, or of that row's
  // last cell when it has fewer. With `atRowStart` it goes to the start of
  // that row instead.
  private removeTableRowAt(
    table: TableAtPosition,
    caretRow: number,
    caretColumn: number,
    atRowStart = false
  ): void {
    const row = table.rows[table.rowIndex]!;
    const first = table.rows[0]!.start;
    const takesLineBreakAfter = row.end < this.text.length;
    const from = takesLineBreakAfter ? row.start : Math.max(row.start - 1, 0);
    const to = takesLineBreakAfter ? row.end + 1 : row.end;
    // Deleting a block up to its end leaves its anchor where the deletion
    // began, which here is the end of the line above: that line keeps what
    // it was.
    const above =
      takesLineBreakAfter || row.start === 0
        ? null
        : lineAtPosition(row.start - 1, this.text);
    const kept = above === null ? null : this.copyOfBlockAt(above.start);
    this.changeTable(this.deletionOf(from, to), (blocks) => {
      if (above !== null) {
        writeBlock(blocks, above.start, kept);
      }
      const rows = this.tableAt(Math.min(first, this.text.length))?.rows ?? [];
      const landing = rows[Math.min(Math.max(caretRow, 0), rows.length - 1)];
      return atRowStart && landing !== undefined
        ? landing.start
        : this.caretInRow(landing, caretColumn, from);
    });
  }

  // Leaves one empty paragraph where the table was.
  private removeTable({ rows }: TableAtPosition): void {
    this.leaveEmptyRow({
      start: rows[0]!.start,
      end: rows[rows.length - 1]!.end,
    });
  }

  private writeAlignments(
    blocks: BlockWriter,
    rows: readonly RangeBounds[],
    alignments: string
  ): void {
    for (const row of rows) {
      blocks.setBlock('table-row', 0, row.start, row.start, alignments);
    }
  }

  // The end of cell `column` of `row`, or of its last cell when it has
  // fewer.
  private caretInRow(
    row: RangeBounds | undefined,
    column: number,
    fallback: number
  ): number {
    if (row === undefined) {
      return Math.min(fallback, this.text.length);
    }
    return (cellByIndex(this.text, row, column) ?? lastCell(this.text, row))
      .end;
  }

  // A table command as one undo step: `edits` in order, each against the
  // text the one before it left, then the block writes of `finish`, which
  // returns where the caret goes.
  private changeTable(
    edits: readonly TextEdit[],
    finish: (blocks: BlockWriter) => number
  ): void {
    if (edits.length === 0) {
      this.recordFormatting();
    }
    this.applyModelEdits(edits, 'other', false);
    this.finishTableEdit(finish);
    this.typing.resetForSelectionChange(this.selection);
    this.projector.invalidate();
    if (edits.length > 0) {
      this.renderEdit();
      return;
    }
    this.render();
    this.scrollCaretIntoView();
    this.emitSelection();
    this.emitFormattingChanged();
  }

  private moveCaretTo(offset: number): void {
    this.selection = { start: offset, end: offset };
    this.selectionBackward = false;
    this.session.scoped('formatting', () => this.writeSelectionToDom());
    this.resetTypingAfterSelectionMove();
    this.scrollCaretIntoView();
    this.emitSelectionMoved();
  }

  private copyOfBlockAt(lineStart: number): BlockRange | null {
    const block = this.blockStore.blockStartingAt(lineStart);
    return block === null ? null : { ...block };
  }

  // `edit` made to keep table rows apart from each other and from any other
  // line. A row selected from its start, or to its end, with the line break
  // beside it goes as a whole; any other row loses only the text of its
  // cells. Two tables keep an empty line between them.
  private tableEditFor(edit: TextEdit): TableEdit {
    const { editStart: start, insertedText } = edit;
    const end = start + edit.deletedText.length;
    const first = lineAtPosition(start, this.text);
    const last = lineAtPosition(end, this.text);
    const firstTable = this.tableAt(start);
    const lastTable = this.tableAt(end);
    if (
      first.start === last.start ||
      (lastTable === null &&
        !linesTouching({ start, end }, this.text).some((line) =>
          this.isTableRowAt(line.start)
        )) ||
      this.isBreakOfEmptyLine(edit, first, last)
    ) {
      return firstTable !== null && first.start === last.start
        ? {
            edits: this.cellEdits(edit),
            caret: start + withoutCellBreaks(insertedText).length,
          }
        : { edits: [edit] };
    }

    const dropsFirstRow =
      firstTable !== null &&
      start === first.start &&
      (insertedText.length === 0 || isTableWithin(firstTable, end));
    const keepsFirstRow = firstTable !== null && !dropsFirstRow;
    const dropsLastRow = lastTable !== null && end === last.end;
    const keepsLastRow = lastTable !== null && !dropsLastRow;
    const dropsFirstLine = dropsFirstRow && insertedText.length === 0;
    const rowAbove = dropsFirstLine
      ? firstTable.rows[firstTable.rowIndex - 1]
      : undefined;
    const rowBelow = dropsLastRow
      ? lastTable.rows[lastTable.rowIndex + 1]
      : undefined;
    const joinsTables =
      (keepsFirstRow || rowAbove !== undefined) &&
      (keepsLastRow || rowBelow !== undefined) &&
      firstTable!.rows[0]!.start !== lastTable!.rows[0]!.start;

    let from = keepsFirstRow ? first.end : start;
    let to = keepsLastRow ? last.start : end;
    let caret =
      start +
      (keepsFirstRow ? withoutCellBreaks(insertedText) : insertedText).length;
    let lineBreaks = joinsTables ? 1 : 0;
    const blocksBelow: (BlockRange | null)[] = joinsTables ? [null] : [];
    let head: RangeBounds | undefined = dropsFirstLine ? undefined : first;
    if (!dropsLastRow) {
      lineBreaks += !dropsFirstLine && (keepsFirstRow || keepsLastRow) ? 1 : 0;
      if (dropsFirstLine || lineBreaks > 0) {
        const isEmptied = !keepsLastRow && end === last.end;
        blocksBelow.push(isEmptied ? null : this.copyOfBlockAt(last.start));
      }
    } else if (joinsTables) {
      lineBreaks = dropsFirstLine ? 0 : 1;
    } else if (dropsFirstLine && rowBelow !== undefined) {
      to = rowBelow.start;
    } else if (dropsFirstLine && rowAbove !== undefined) {
      from = rowAbove.end;
      caret = rowAbove.end;
      head = rowAbove;
    } else if (dropsFirstLine) {
      blocksBelow.push(null);
    }
    if (this.isTableRowAt(last.end + 1)) {
      blocksBelow.push(this.copyOfBlockAt(last.end + 1));
    }

    const headBlock =
      head === undefined || dropsFirstRow === (head === first)
        ? null
        : this.copyOfBlockAt(head.start);
    return {
      edits: [
        ...(keepsLastRow ? this.cellEdits(this.deletion(last.start, end)) : []),
        {
          editStart: from,
          deletedText: this.text.slice(from, to),
          insertedText:
            (keepsFirstRow ? '' : insertedText) + '\n'.repeat(lineBreaks),
        },
        ...(keepsFirstRow
          ? this.cellEdits({
              editStart: start,
              deletedText: this.text.slice(start, first.end),
              insertedText,
            })
          : []),
      ].filter((one) => one.deletedText !== one.insertedText),
      finish: (blocks) => {
        if (head !== undefined) {
          writeBlock(blocks, head.start, headBlock);
        }
        let lineStart =
          head === undefined ? start : lineAtPosition(caret, this.text).end + 1;
        for (const block of blocksBelow) {
          writeBlock(blocks, lineStart, block);
          lineStart = lineAtPosition(lineStart, this.text).end + 1;
        }
        return caret;
      },
    };
  }

  // Whether `edit` only takes out an empty line, with a table on one side of it
  // at most.
  private isBreakOfEmptyLine(
    { deletedText, insertedText }: TextEdit,
    first: RangeBounds,
    last: RangeBounds
  ): boolean {
    const empty = [first, last].find((line) => this.isEmptyParagraph(line));
    return (
      deletedText === '\n' &&
      insertedText.length === 0 &&
      empty !== undefined &&
      !(this.isTableRowAt(empty.start - 1) && this.isTableRowAt(empty.end + 1))
    );
  }

  private deletion(from: number, to: number): TextEdit {
    return {
      editStart: from,
      deletedText: this.text.slice(from, to),
      insertedText: '',
    };
  }

  // An edit inside one table row: text going in loses its tabs and line
  // breaks, and a deletion across cells empties them without joining them,
  // as one edit per cell, last one first.
  private cellEdits(edit: TextEdit): TextEdit[] {
    const { editStart, deletedText } = edit;
    const insertedText = withoutCellBreaks(edit.insertedText);
    const edits: TextEdit[] = [];
    const parts = deletedText.split(TABLE_CELL_SEPARATOR);
    let end = editStart + deletedText.length;
    for (let index = parts.length - 1; index > 0; index--) {
      const part = parts[index]!;
      if (part.length > 0) {
        edits.push({
          editStart: end - part.length,
          deletedText: part,
          insertedText: '',
        });
      }
      end -= part.length + 1;
    }
    if (parts[0]!.length > 0 || insertedText.length > 0) {
      edits.push({ editStart, deletedText: parts[0]!, insertedText });
    }
    return edits;
  }

  private changeListDepthBy(delta: number): void {
    if (this.isInTableRowsOnly()) {
      return;
    }
    this.editBlocks(() =>
      this.blockCoordinator.changeListDepthBy(delta, this.selection, this.text)
    );
  }

  private toggleTaskItemsChecked(selection: RangeBounds): void {
    this.editBlocks(() =>
      this.blockCoordinator.toggleTaskListItemChecked(selection, this.text)
    );
  }

  private editBlocks(edit: () => boolean): void {
    this.recordFormatting();
    if (!this.session.scoped('processing', edit)) {
      this.history.discardFormatting();
      return;
    }
    this.render();
    this.emitFormattingChanged();
  }

  private toggleListType(type: BlockType): void {
    if (this.isInTableRowsOnly()) {
      return;
    }
    // Also reached from Enter and Backspace, which never run mid-composition.
    this.recordFormatting();
    this.session.scoped('processing', () =>
      this.blockCoordinator.toggleListType(type, this.selection, this.text)
    );
    this.render();
    this.emitFormattingChanged();
  }

  private toggleBlock(type: BlockType, level: number): void {
    if (this.isInTableRowsOnly()) {
      return;
    }
    this.recordFormatting();
    const { start, end } = this.selection;
    const hasCodeLine = this.session.scoped('processing', () => {
      this.blockCoordinator.toggleBlock(type, level, this.selection, this.text);
      return this.pipeline.clearStylesOnCodeLines(this.text, start, end);
    });
    if (hasCodeLine) {
      this.projector.stylesChanged(start, end);
      this.typing.resetForSelectionChange(this.selection);
    }
    this.render();
    this.emitFormattingChanged();
  }

  private toggleInlineStyle(type: PendingStyleType): void {
    this.command(() => {
      const { start, end } = this.selection;
      const lines = linesTouching(this.selection, this.text);
      const styled = lines.filter((line) => !this.isCodeLineAt(line.start));
      if (styled.length === 0) {
        return;
      }
      // A caret toggle changes no store, so there is nothing to undo; what
      // is typed with it is a step of its own, though.
      if (start !== end) {
        this.recordFormatting();
      } else {
        this.history.breakGroup();
      }
      if (start !== end) {
        this.session.scoped('processing', () => {
          if (styled.length === lines.length) {
            this.formattingStore.toggleStyle(type, start, end, this.text);
          } else {
            this.toggleStyleOnLines(type, styled);
          }
        });
        this.projector.stylesChanged(start, end);
      }
      if (start === end) {
        this.typing.toggleStyle(type, start);
        this.emitState();
        return;
      }
      // The store just changed under the selection, so what typing over it
      // carries is re-read from there: typing "XYZ" over a word bolded a
      // moment ago keeps all of it bold, not only the "X" that took the
      // replaced range.
      this.typing.resetForSelectionChange(this.selection);
      this.render();
      this.emitFormattingChanged();
    });
  }

  private toggleStyleOnLines(
    type: PendingStyleType,
    lines: readonly RangeBounds[]
  ): void {
    const { start, end } = this.selection;
    const ranges = lines
      .map((line) => ({
        start: Math.max(line.start, start),
        end: Math.min(line.end, end),
      }))
      .filter((range) => range.start < range.end);
    const wasActive = ranges.every((range) =>
      this.formattingStore.isStyleFullyActive(type, range.start, range.end)
    );
    for (const range of ranges) {
      if (wasActive) {
        this.formattingStore.removeType(type, range.start, range.end);
      } else {
        this.formattingStore.addRange({ type, ...range });
      }
    }
  }

  // The argument is markdown, as the API documents and both natives do
  // (`pasteMarkdown`): it is parsed and inserted at the selection with its
  // styles and blocks, as one undo step, and takes no style pending at the
  // caret. Empty text is a no-op even over a selection. Asynchronous, like an
  // import: the editor is inert while the parse runs. A lone line break is
  // Enter, exiting an empty list item as the key does.
  async insertText(markdown: string): Promise<void> {
    if (this.destroyed || markdown.length === 0) {
      return;
    }
    const source = normalizeLineEndings(markdown);
    if (this.isCodeLineAt(this.selection.start)) {
      this.command(() => this.insertCode(source));
      return;
    }
    if (source === '\n' && !this.isTableRowAt(this.selection.start)) {
      this.command(() => this.insertNewline());
      return;
    }
    const parsed = await this.parseInert(source);
    if (this.destroyed) {
      return;
    }
    this.command(() => this.insertParsed(withEdgeWhitespace(source, parsed)));
  }

  insertImage(url: string, alt: string): void {
    this.command(() =>
      this.insertParsed({
        plainText: IMAGE_PLACEHOLDER,
        formattingRanges: [createImageRange(0, url, alt)],
        blockRanges: [],
      })
    );
  }

  private insertCode(code: string): void {
    const language = this.blockStore.blockAt(
      this.selection.start,
      this.text
    )?.language;
    const blockRanges: BlockRange[] = [];
    let lineStart = 0;
    for (const line of code.split('\n')) {
      blockRanges.push(
        createBlockRange('code-block', lineStart, lineStart, 0, language)
      );
      lineStart += line.length + 1;
    }
    this.insertParsed({ plainText: code, formattingRanges: [], blockRanges });
  }

  private insertParsed({
    plainText,
    formattingRanges,
    blockRanges,
  }: ParseResult): void {
    const { start, end } = this.selection;
    if (plainText.length === 0 && start === end) {
      return;
    }
    const line = lineAtPosition(start, this.text);
    const lastLine = lineAtPosition(end, this.text);
    const table = this.tableAt(start);
    const intoCell =
      table !== null &&
      (start > line.start || end <= line.end || !isTableWithin(table, end));
    const startsInRow = blockRanges.some(
      (block) => isTableRow(block) && block.start === 0
    );
    const endsInRow = blockRanges.some(
      (block) => isTableRow(block) && block.end === plainText.length
    );
    const breakBefore =
      !intoCell &&
      startsInRow &&
      (start > line.start || this.isTableRowAt(line.start - 1));
    const breakAfter =
      !intoCell &&
      endsInRow &&
      (end < lastLine.end || this.isTableRowAt(lastLine.end + 1));
    const rowBelow =
      breakAfter && end === lastLine.end
        ? this.copyOfBlockAt(lastLine.end + 1)
        : null;
    const contentStart = start + (breakBefore ? 1 : 0);
    const atLineStart = breakBefore || start === line.start;
    const changed = this.applyKeepingRows(
      {
        editStart: start,
        deletedText: this.text.slice(start, end),
        insertedText:
          (breakBefore ? '\n' : '') + plainText + (breakAfter ? '\n' : ''),
      },
      'other',
      false
    );
    if (!changed) {
      return;
    }
    if (breakAfter) {
      const caret = contentStart + plainText.length;
      this.selection = { start: caret, end: caret };
      this.history.moveCaret(caret);
    }
    this.session.scoped('processing', () => {
      for (const range of formattingRanges) {
        this.formattingStore.addRange({
          ...range,
          start: range.start + contentStart,
          end: range.end + contentStart,
        });
      }
      // A block on the first inserted line only applies when that line
      // starts there; inserted mid-line, the line keeps its own block.
      const blocks = intoCell
        ? []
        : blockRanges.filter((block) => block.start > 0 || atLineStart);
      if (blocks.length > 0) {
        this.blockStore.edit(this.text, (writer) => {
          if (breakBefore && start === line.start) {
            writer.removeBlock(start, start);
          }
          if (rowBelow !== null) {
            const gap = contentStart + plainText.length + 1;
            writer.removeBlock(gap, gap);
            writeBlock(writer, gap + 1, rowBelow);
          }
          for (const block of blocks) {
            writer.setBlock(
              block.type,
              block.level,
              block.start + contentStart,
              block.start + contentStart,
              blockWord(block),
              block.checked
            );
          }
        });
      }
      this.pipeline.clearStylesOnCodeLines(
        this.text,
        start,
        lineAtPosition(contentStart + plainText.length, this.text).end
      );
    });
    this.projector.invalidate();
    this.renderEdit();
  }

  private replaceSelection(insertedText: string): void {
    const { start, end } = this.selection;
    this.applyEdit({
      editStart: start,
      deletedText: this.text.slice(start, end),
      insertedText,
    });
  }

  private replaceTargetRange(event: InputEvent, insertedText: string): void {
    const target = this.modelRangeFromTargetRanges(event) ?? this.selection;
    if (insertedText.length === 0 && target.start === target.end) {
      return;
    }
    if (
      insertedText === '\n' &&
      target.start === this.selection.start &&
      target.end === this.selection.end
    ) {
      this.insertNewline();
      return;
    }
    const deletedText = this.text.slice(target.start, target.end);
    this.applyEdit(
      { editStart: target.start, deletedText, insertedText },
      {
        kind:
          deletedText.length === 0 && !insertedText.includes('\n')
            ? 'typing'
            : 'other',
      }
    );
  }

  private modelRangeFromTargetRanges(event: InputEvent): RangeBounds | null {
    if (typeof event.getTargetRanges !== 'function') {
      return null;
    }
    const [target] = event.getTargetRanges();
    if (target === undefined) {
      return null;
    }
    const start = this.mapper.modelOffsetFromDom(
      target.startContainer,
      target.startOffset
    );
    const end = this.mapper.modelOffsetFromDom(
      target.endContainer,
      target.endOffset
    );
    if (start === null || end === null) {
      return null;
    }
    const from = this.snapToModel(Math.min(start, end));
    const to = this.snapToModel(Math.max(start, end));
    return { start: from, end: to };
  }

  // Deletes back to the event's target range, else to `fallback`. A fallback
  // that makes no progress (caret at a line start) deletes the newline.
  // `kind` is `deleting` for a single character, so a run of them is one
  // undo step.
  private deleteBackwardTo(
    event: InputEvent,
    fallback: number,
    kind: EditKind = 'other'
  ): void {
    const { start, end } = this.selection;
    if (start !== end) {
      this.replaceSelection('');
      return;
    }
    const table = this.tableAt(start);
    if (table !== null && start === table.cell.start) {
      this.leaveCellBackward(table);
      return;
    }
    if (this.leaveBlockAtLineStart(start) || start === 0) {
      return;
    }
    if (table === null && this.staysOutOfTable(start, -1)) {
      this.moveCaretTo(start - 1);
      return;
    }
    const cell = table?.cell ?? null;
    if (
      this.deleteLinkAt(start - 1) ||
      this.deleteTargetRange(event, kind, cell)
    ) {
      return;
    }
    const from =
      fallback < start
        ? fallback
        : start - graphemeLengthBefore(this.text, start);
    this.deleteRange(
      { start: Math.max(from, cell?.start ?? 0), end: start },
      kind
    );
  }

  private deleteForwardTo(
    event: InputEvent,
    fallback: number,
    kind: EditKind = 'other'
  ): void {
    const { start, end } = this.selection;
    if (start !== end) {
      this.replaceSelection('');
      return;
    }
    // Delete at the end of a cell does nothing: the cells stay apart.
    const cell = this.tableAt(end)?.cell ?? null;
    if (
      end >= this.text.length ||
      end === cell?.end ||
      (cell === null && this.staysOutOfTable(end, 1))
    ) {
      return;
    }
    if (this.deleteLinkAt(end) || this.deleteTargetRange(event, kind, cell)) {
      return;
    }
    const to =
      fallback > end ? fallback : end + graphemeLengthAfter(this.text, end);
    this.deleteRange(
      { start: end, end: Math.min(to, cell?.end ?? this.text.length) },
      kind
    );
  }

  // `within` keeps the deletion inside a table cell.
  private deleteTargetRange(
    event: InputEvent,
    kind: EditKind,
    within: RangeBounds | null = null
  ): boolean {
    const target = this.modelRangeFromTargetRanges(event);
    if (target === null || target.start >= target.end) {
      return false;
    }
    const start = Math.max(target.start, within?.start ?? target.start);
    const end = Math.min(target.end, within?.end ?? target.end);
    if (start < end) {
      this.deleteRange({ start, end }, kind);
    }
    return true;
  }

  private deleteRange(
    { start, end }: RangeBounds,
    kind: EditKind = 'other'
  ): void {
    this.applyEdit(
      {
        editStart: start,
        deletedText: this.text.slice(start, end),
        insertedText: '',
      },
      { kind }
    );
  }

  // Deleting into a link deletes all of it: backspace as on both natives,
  // forward delete as on iOS. Deleting one character would leave the rest
  // still linking to the url.
  private deleteLinkAt(position: number): boolean {
    const link = this.formattingStore.rangeOfType('link', position);
    if (link === null) {
      return false;
    }
    this.deleteRange(link);
    return true;
  }

  // The native keystroke choreography: model phase, render phase, then
  // events, in the iOS order.
  // `caret` overrides where the caret lands; `render: false` leaves the DOM
  // to the IME. `kind` decides whether the edit joins the open undo step.
  private applyEdit(
    edit: TextEdit,
    {
      caret,
      render = true,
      kind = 'other',
    }: { caret?: number; render?: boolean; kind?: EditKind } = {}
  ): void {
    if (!this.applyKeepingRows(edit, kind, true, caret)) {
      return;
    }
    if (render) {
      this.renderEdit();
    } else {
      this.emitTextEdited();
    }
  }

  // Applies `edit` as `tableEditFor` plans it. False when nothing is left to
  // change but the caret.
  private applyKeepingRows(
    edit: TextEdit,
    kind: EditKind,
    withPendingStyles: boolean,
    caret?: number
  ): boolean {
    const { edits, finish, ...plan } = this.tableEditFor(edit);
    if (edits.length === 0) {
      this.moveCaretTo(edit.editStart);
      return false;
    }
    this.applyModelEdits(
      edits,
      kind,
      withPendingStyles,
      finish === undefined ? (caret ?? plan.caret) : undefined
    );
    if (finish !== undefined) {
      this.finishTableEdit(finish);
      this.projector.invalidate();
    }
    return true;
  }

  private finishTableEdit(finish: (blocks: BlockWriter) => number): void {
    this.session.scoped('processing', () => {
      let caret = 0;
      this.blockStore.edit(this.text, (blocks) => {
        caret = finish(blocks);
      });
      this.selection = { start: caret, end: caret };
      this.selectionBackward = false;
      this.history.moveCaret(caret);
    });
  }

  private renderEdit(): void {
    if (this.isCodeLineAt(this.selection.start)) {
      this.typing.resetForSelectionChange(this.selection);
    }
    this.render();
    this.scrollCaretIntoView();
    this.emitTextEdited();
  }

  // The edits as one undo step, each against the text the one before it
  // left. `caret` is where the last one lands.
  private applyModelEdits(
    edits: readonly TextEdit[],
    kind: EditKind,
    withPendingStyles: boolean,
    caret?: number
  ): void {
    edits.forEach((edit, index) =>
      this.applyModelEdit(
        edit,
        kind,
        index === edits.length - 1 ? caret : undefined,
        withPendingStyles,
        index > 0
      )
    );
  }

  // Text, stores and caret only; no DOM, no events. The one place text
  // changes, and so the one place it is recorded.
  private applyModelEdit(
    edit: TextEdit,
    kind: EditKind,
    caret?: number,
    withPendingStyles = true,
    joinsLastStep = false
  ): void {
    const { editStart, deletedText, insertedText } = edit;
    const text =
      this.text.slice(0, editStart) +
      insertedText +
      this.text.slice(editStart + deletedText.length);
    const landing = codePointBoundaryAtOrBefore(
      text,
      clamp(caret ?? editStart + insertedText.length, 0, text.length)
    );
    if (joinsLastStep) {
      this.history.append(edit, landing);
    } else {
      this.history.record(edit, kind, this.captureSnapshot, landing);
    }
    this.session.scoped('processing', () => {
      this.text = text;
      this.pipeline.processTextChange(this.text, {
        editStart,
        deletedText,
        insertedText,
        pendingStyles: withPendingStyles ? this.typing.styles : [],
        pendingStyleRemovals: withPendingStyles
          ? this.typing.styleRemovals
          : [],
      });
      this.projector.textEdited(
        editStart,
        deletedText.length,
        insertedText,
        this.text
      );
      this.selection = { start: landing, end: landing };
      this.selectionBackward = false;
    });
  }

  // The history packs what it keeps, so the live ranges are handed over as
  // they are.
  private readonly captureSnapshot = (): ModelSnapshot => ({
    formatting: this.formattingStore.allRanges,
    blocks: this.blockStore.allRanges,
    selection: { ...this.selection },
    backward: this.selectionBackward,
  });

  // Rewinds or replays one history entry: the text by splicing its edits
  // (no pipeline - the ranges come from the snapshot, not from adjusting),
  // then the ranges and selection `target` holds.
  private restore(
    edits: readonly TextEdit[],
    direction: 'undo' | 'redo',
    target: ModelSnapshot
  ): void {
    const previousText = this.text;
    const previousSelection = this.selection;
    this.session.scoped('processing', () => {
      let text = this.text;
      if (direction === 'undo') {
        for (let i = edits.length - 1; i >= 0; i--) {
          const { editStart, deletedText, insertedText } = edits[i]!;
          text =
            text.slice(0, editStart) +
            deletedText +
            text.slice(editStart + insertedText.length);
        }
      } else {
        for (const { editStart, deletedText, insertedText } of edits) {
          text =
            text.slice(0, editStart) +
            insertedText +
            text.slice(editStart + deletedText.length);
        }
      }
      this.text = text;
      // Fresh objects from the history: the stores may mutate them.
      this.formattingStore.setRanges([...target.formatting]);
      this.blockStore.setRanges([...target.blocks]);
      // The ranges come back wholesale, so any line may differ.
      this.projector.invalidate();
      this.selection = { ...target.selection };
      this.selectionBackward = target.backward;
    });
    this.typing.resetForSelectionChange(this.selection);
    this.render();
    this.scrollCaretIntoView();
    // A step that only restyled leaves the text, and often the selection, as
    // they were: reporting them would tell `onChangeText` about a change that
    // did not happen. State, markdown and history deduplicate themselves.
    if (this.text !== previousText) {
      this.emitText();
    }
    if (
      this.selection.start !== previousSelection.start ||
      this.selection.end !== previousSelection.end
    ) {
      this.emitSelection();
    }
    this.emitFormattingChanged();
  }

  private recordFormatting(): void {
    this.history.recordFormatting(this.captureSnapshot);
  }

  // A scripted caret write does not scroll. Only after edits: a selection
  // the user moved is already in view.
  private scrollCaretIntoView(): void {
    if (!this.hasFocus()) {
      return;
    }
    const box = this.caretBoxAtOffset(this.selection.end);
    if (box !== null && !isZeroBox(box)) {
      scrollBoxIntoView(this.root, box);
    }
  }

  private render(): void {
    // The IME owns the DOM; the render after `compositionend` catches up.
    if (this.session.isComposing) {
      return;
    }
    this.session.scoped('formatting', () => {
      this.root.toggleAttribute(
        'data-empty',
        this.text.length === 0 && this.blockStore.isEmpty
      );
      this.renderer.render(
        this.projector.project(this.text, this.blockStore.allRanges)
      );
      this.codeTokens.paint();
      this.writeSelectionToDom();
    });
  }

  // A grammar loaded or the configuration changed. An edit in flight paints
  // when it renders.
  private handleHighlightingChange = (): void => {
    this.codeTokens.forgetTokens();
    if (!this.session.isComposing && this.pendingNativeEdit === null) {
      this.codeTokens.paint();
    }
  };

  private writeSelectionToDom(): void {
    // Moving the selection under an IME moves its composition with it.
    if (!this.hasFocus() || this.session.isComposing) {
      return;
    }
    const domSelection = this.root.ownerDocument.getSelection();
    if (domSelection === null) {
      return;
    }
    const { start, end } = this.selection;
    const collapsed = start === end;
    const anchorOffset = this.selectionBackward ? end : start;
    const focusOffset = this.selectionBackward ? start : end;
    const current = this.mapper.modelSelectionFromDom(domSelection);
    if (
      current !== null &&
      current.anchor === anchorOffset &&
      current.focus === focusOffset &&
      isCaret(domSelection) === collapsed
    ) {
      return;
    }
    const anchor = this.mapper.domPositionFromModelOffset(anchorOffset);
    const focus = collapsed
      ? anchor
      : this.mapper.domPositionFromModelOffset(focusOffset);
    if (anchor === null || focus === null) {
      return;
    }
    domSelection.setBaseAndExtent(
      anchor.node,
      anchor.offset,
      focus.node,
      focus.offset
    );
  }

  private hasFocus(): boolean {
    return this.root.contains(this.root.ownerDocument.activeElement);
  }

  private setOwnedAttribute(name: string, value: string): void {
    this.root.setAttribute(name, value);
    this.ownedAttributes.push(name);
  }

  private emitText(): void {
    if (this.session.shouldSuppressEvents) {
      return;
    }
    this.callbacks.onChangeText?.(this.text);
  }

  private emitSelection(): void {
    if (this.session.shouldSuppressEvents) {
      return;
    }
    // Copies: a consumer keeping or mutating what it is handed must not
    // reach into the host.
    this.callbacks.onChangeSelection?.({ ...this.selection });
  }

  private emitState(): void {
    if (this.session.shouldSuppressEvents) {
      return;
    }
    const state = buildInputState(
      this.formattingStore,
      this.blockStore,
      this.typing,
      this.selection,
      this.text
    );
    if (
      this.lastEmittedState !== null &&
      sameInputState(state, this.lastEmittedState)
    ) {
      return;
    }
    this.lastEmittedState = state;
    this.callbacks.onChangeState?.(copyInputState(state));
  }

  private emitMarkdown(): void {
    if (
      this.session.shouldSuppressEvents ||
      !this.markdownEmitEnabled ||
      !this.callbacks.onChangeMarkdown
    ) {
      return;
    }
    if (!this.inputCoreSettled) {
      this.markdownEmitHeld = true;
      return;
    }
    const markdown = this.getMarkdown();
    if (markdown === this.lastEmittedMarkdown) {
      return;
    }
    this.lastEmittedMarkdown = markdown;
    this.callbacks.onChangeMarkdown(markdown);
  }

  // Only when the answer flips, so typing emits nothing past its first key.
  private emitHistoryState(): void {
    if (this.session.shouldSuppressEvents) {
      return;
    }
    const state = this.history.state;
    if (
      state.canUndo === this.lastEmittedHistory.canUndo &&
      state.canRedo === this.lastEmittedHistory.canRedo
    ) {
      return;
    }
    this.lastEmittedHistory = state;
    this.callbacks.onChangeHistoryState?.(state);
  }

  private emitTextEdited(): void {
    this.emitText();
    this.emitSelection();
    this.emitState();
    this.emitMarkdown();
    this.emitHistoryState();
  }

  private emitFormattingChanged(): void {
    this.emitState();
    this.emitMarkdown();
    this.emitHistoryState();
  }

  private emitSelectionMoved(): void {
    this.emitSelection();
    this.emitState();
  }
}

interface CaretBox {
  left: number;
  top: number;
  width: number;
  height: number;
}

function firstTextRowBottom(line: HTMLElement, box: DOMRect): number {
  const range = measuringRange(line.ownerDocument);
  range.selectNodeContents(line);
  const first =
    typeof range.getClientRects === 'function'
      ? range.getClientRects()[0]
      : undefined;
  return first === undefined || isZeroBox(first) ? box.bottom : first.bottom;
}

// The viewport box of a caret at `position`. Uses the last client rect: at a
// soft wrap the bounding box is anchored at the previous line's end. An empty
// line's caret (before its lone `<br>`) has no rects in Blink or WebKit, so
// the `<br>` stands in: it respects list indent and RTL, and has text height.
function caretBoxAt(document: Document, position: DomPosition): CaretBox {
  const range = measuringRange(document);
  range.setStart(position.node, position.offset);
  range.collapse(true);
  // Neither is implemented by every DOM (jsdom has neither).
  if (typeof range.getClientRects === 'function') {
    const rects = range.getClientRects();
    const last = rects.length > 0 ? rects[rects.length - 1]! : null;
    if (last !== null && !isZeroBox(last)) {
      return last;
    }
  }
  const rect =
    typeof range.getBoundingClientRect === 'function'
      ? range.getBoundingClientRect()
      : ZERO_BOX;
  if (!isZeroBox(rect)) {
    return rect;
  }
  const element =
    position.node.nodeType === Node.ELEMENT_NODE
      ? (position.node as Element)
      : position.node.parentElement;
  if (element === null) {
    return rect;
  }
  const besideImage = caretBoxBesideImage(position);
  if (besideImage !== null) {
    return besideImage;
  }
  for (const candidate of [lineBreakOf(element), element]) {
    const box = candidate?.getBoundingClientRect();
    if (box !== undefined && !isZeroBox(box)) {
      return { left: box.left, top: box.top, width: 0, height: box.height };
    }
  }
  return rect;
}

// The box the text of a line or table cell takes, and the height of one line of
// it. A cell is as tall as its row, whatever its own text needs.
function contentBox(element: Element): {
  left: number;
  right: number;
  top: number;
  bottom: number;
  lineHeight: number;
} {
  const box = element.getBoundingClientRect();
  const style = element.ownerDocument.defaultView?.getComputedStyle(element);
  const edge = (side: 'Top' | 'Bottom' | 'Left' | 'Right') =>
    (parseFloat(style?.[`padding${side}`] ?? '') || 0) +
    (parseFloat(style?.[`border${side}Width`] ?? '') || 0);
  const top = box.top + edge('Top');
  const lineHeight =
    parseFloat(style?.lineHeight ?? '') || box.bottom - edge('Bottom') - top;
  const text = element.ownerDocument.createRange();
  text.selectNodeContents(element);
  const rects = [...(text.getClientRects?.() ?? [])];
  return {
    left: box.left + edge('Left'),
    right: box.right - edge('Right'),
    top,
    bottom: Math.max(top + lineHeight, ...rects.map((rect) => rect.bottom)),
    lineHeight,
  };
}

// `caretPositionFromPoint` is the standard and `caretRangeFromPoint` what
// WebKit has; neither exists in every DOM.
function positionFromPoint(
  document: Document,
  x: number,
  y: number
): DomPosition | null {
  const source = document as Document & {
    caretPositionFromPoint?: (
      x: number,
      y: number
    ) => { offsetNode: Node; offset: number } | null;
    caretRangeFromPoint?: (x: number, y: number) => Range | null;
  };
  if (typeof source.caretPositionFromPoint === 'function') {
    const position = source.caretPositionFromPoint(x, y);
    return position === null
      ? null
      : { node: position.offsetNode, offset: position.offset };
  }
  if (typeof source.caretRangeFromPoint === 'function') {
    const range = source.caretRangeFromPoint(x, y);
    return range === null
      ? null
      : { node: range.startContainer, offset: range.startOffset };
  }
  return null;
}

function isRightToLeft(element: Element): boolean {
  return (
    element.ownerDocument.defaultView?.getComputedStyle(element).direction ===
    'rtl'
  );
}

function caretBoxBesideImage({ node, offset }: DomPosition): CaretBox | null {
  const next = node.childNodes[offset];
  const previous = node.childNodes[offset - 1];
  const image =
    next !== undefined && isImageRun(next)
      ? next
      : previous !== undefined && isImageRun(previous)
        ? previous
        : null;
  if (image === null) {
    return null;
  }
  const box = image.getBoundingClientRect();
  if (isZeroBox(box)) {
    return null;
  }
  const atLeadingEdge = (image === next) !== isRightToLeft(image);
  return {
    left: atLeadingEdge ? box.left : box.right,
    top: box.top,
    width: 0,
    height: box.height,
  };
}

// One `Range` per document for caret measurements, reused rather than
// dropped: every live `Range` is updated by each DOM mutation until it is
// collected, so one per call slows later renders (see `textLengthBefore`).
const measuringRanges = new WeakMap<Document, Range>();

function measuringRange(document: Document): Range {
  let range = measuringRanges.get(document);
  if (range === undefined) {
    range = document.createRange();
    measuringRanges.set(document, range);
  }
  return range;
}

function lineBreakOf(line: Element): Element | null {
  for (const child of line.children) {
    if (child.nodeName === 'BR') {
      return child;
    }
  }
  return null;
}

const ZERO_BOX: CaretBox = { left: 0, top: 0, width: 0, height: 0 };

// Two physical pixels, as Android reports it (`2f / density`).
function caretWidth(document: Document): number {
  return 2 / (document.defaultView?.devicePixelRatio || 1);
}

// `scrollIntoView({ block: 'nearest' })` for a rect: scrolling the run span
// would align a multi-line run by its edge, not by the caret.
function scrollBoxIntoView(element: HTMLElement, box: CaretBox): void {
  const document = element.ownerDocument;
  const view = document.defaultView;
  let { top, left } = box;
  const { width, height } = box;
  for (
    let current: HTMLElement | null = element;
    current !== null &&
    current !== document.body &&
    current !== document.documentElement;
    current = current.parentElement
  ) {
    if (!isScrollContainer(current)) {
      continue;
    }
    const rect = current.getBoundingClientRect();
    const viewTop = rect.top + current.clientTop;
    const viewLeft = rect.left + current.clientLeft;
    const dy = scrollDelta(top, height, viewTop, current.clientHeight);
    const dx = scrollDelta(left, width, viewLeft, current.clientWidth);
    if (dy === 0 && dx === 0) {
      continue;
    }
    const scrollTop = current.scrollTop;
    const scrollLeft = current.scrollLeft;
    current.scrollTop += dy;
    current.scrollLeft += dx;
    top -= current.scrollTop - scrollTop;
    left -= current.scrollLeft - scrollLeft;
  }
  if (view === null) {
    return;
  }
  const dy = scrollDelta(top, height, 0, view.innerHeight);
  const dx = scrollDelta(left, width, 0, view.innerWidth);
  if (dy !== 0 || dx !== 0) {
    view.scrollBy(dx, dy);
  }
}

function scrollDelta(
  start: number,
  size: number,
  viewStart: number,
  viewSize: number
): number {
  if (start < viewStart) {
    return start - viewStart;
  }
  const overflow = start + size - (viewStart + viewSize);
  // A box taller than the view keeps its start in view.
  return overflow > 0 ? Math.min(overflow, start - viewStart) : 0;
}

function isScrollContainer(element: HTMLElement): boolean {
  if (
    element.scrollHeight <= element.clientHeight &&
    element.scrollWidth <= element.clientWidth
  ) {
    return false;
  }
  const style = element.ownerDocument.defaultView?.getComputedStyle(element);
  return (
    style !== undefined &&
    /(auto|scroll|overlay)/.test(`${style.overflowY} ${style.overflowX}`)
  );
}

// What the natives' Int32 command arguments receive: the fraction dropped,
// NaN as 0 (Android's `getInt`). Infinities are left for the clamp.
function toOffset(value: number): number {
  return Number.isNaN(value) ? 0 : Math.trunc(value);
}

function isZeroBox(box: CaretBox): boolean {
  return box.left === 0 && box.top === 0 && box.width === 0 && box.height === 0;
}

function setAttributeIfAbsent(
  element: HTMLElement,
  name: string,
  value: string
): boolean {
  if (element.hasAttribute(name)) {
    return false;
  }
  element.setAttribute(name, value);
  return true;
}

function isModPressed(event: KeyboardEvent, apple: boolean): boolean {
  return apple
    ? event.metaKey && !event.ctrlKey
    : event.ctrlKey && !event.metaKey;
}

function historyShortcut(
  event: KeyboardEvent,
  apple: boolean
): 'undo' | 'redo' | null {
  if (event.altKey || !isModPressed(event, apple)) {
    return null;
  }
  const key = event.key.toLowerCase();
  if (key === 'z') {
    return event.shiftKey ? 'redo' : 'undo';
  }
  if (key === 'y' && !apple && !event.shiftKey) {
    return 'redo';
  }
  return null;
}

// Taken on keydown because not every engine raises a cancelable
// `formatBold` for these.
function formatShortcut(
  event: KeyboardEvent,
  apple: boolean
): 'bold' | 'italic' | 'underline' | null {
  if (event.altKey || event.shiftKey || !isModPressed(event, apple)) {
    return null;
  }
  switch (event.key.toLowerCase()) {
    case 'b':
      return 'bold';
    case 'i':
      return 'italic';
    case 'u':
      return 'underline';
    default:
      return null;
  }
}

function isApplePlatform(navigator: Navigator | null): boolean {
  const platform =
    (navigator as { userAgentData?: { platform?: string } } | null)
      ?.userAgentData?.platform ??
    navigator?.platform ??
    '';
  return /mac|iphone|ipad|ipod/i.test(platform);
}

// `insertText` and `insertReplacementText` carry their text on `data` in some
// engines and in the data transfer in others.
function insertedTextOf(event: InputEvent): string {
  return normalizeLineEndings(
    event.data ?? event.dataTransfer?.getData('text/plain') ?? ''
  );
}

// md4c drops the whitespace around a document, which an inserted fragment
// needs: `insertText(' and more')` keeps its space. Put back whatever the
// parse dropped from either end of `source`, shifting the ranges past it.
function withEdgeWhitespace(source: string, parsed: ParseResult): ParseResult {
  const leading = /^\s*/.exec(source)![0];
  const trailing = /\s*$/.exec(source)![0];
  if (leading.length === source.length) {
    return { plainText: source, formattingRanges: [], blockRanges: [] };
  }
  const { plainText } = parsed;
  const lead = plainText.startsWith(leading) ? '' : leading;
  const trail = plainText.endsWith(trailing) ? '' : trailing;
  const shift = <T extends { start: number; end: number }>(range: T): T => ({
    ...range,
    start: range.start + lead.length,
    end: range.end + lead.length,
  });
  return {
    plainText: lead + plainText + trail,
    formattingRanges: parsed.formattingRanges.map(shift),
    blockRanges: parsed.blockRanges.map(shift),
  };
}

// The buffer uses bare newlines, so a clipboard's line endings are converted
// rather than stored as text.
function normalizeLineEndings(text: string): string {
  return text.replace(/\r\n?/g, '\n');
}

// The plain text the DOM shows, one line per element child of the root, and
// `point`'s offset in it (null when outside the root). Walks the DOM as is,
// not through the mapper, which only knows the renderer's own lines.
export function readTextFromDom(
  root: HTMLElement,
  point: DomPosition | null = null
): { text: string; caret: number | null } {
  const lines: string[] = [];
  // Length of `lines.join('\n')` so far.
  let length = 0;
  let caret: number | null = null;
  const children = root.childNodes;
  for (let i = 0; i < children.length; i++) {
    const node = children[i]!;
    const isLine = node.nodeType === Node.ELEMENT_NODE;
    const text = shownText(node);
    // A text node an IME or an extension dropped directly under the root
    // belongs to the line it was dropped beside, not to a line of its own.
    const startsLine = isLine || lines.length === 0;
    const nodeStart = startsLine && lines.length > 0 ? length + 1 : length;
    if (point !== null && caret === null) {
      if (point.node === root && point.offset === i) {
        caret = nodeStart;
      } else if (point.node === node || node.contains(point.node)) {
        caret = nodeStart + textLengthBefore(node, point.node, point.offset);
      }
    }
    if (!isLine && text.length === 0) {
      continue;
    }
    if (startsLine) {
      lines.push(text);
    } else {
      lines[lines.length - 1] += text;
    }
    length = nodeStart + text.length;
  }
  if (point !== null && caret === null && point.node === root) {
    caret = length;
  }
  return { text: lines.join('\n'), caret };
}

// The one contiguous edit between two buffers, bounded by their shared prefix
// and suffix. A composition commits as a single replacement, so one window is
// all there is to find.
//
// Where prefix and suffix overlap (`a` + `apple` inserts at 0 or 1), `caret`
// picks the placement ending at it, like ProseMirror's `findDiff`; otherwise
// the longest prefix wins.
export function diffEdit(
  previous: string,
  next: string,
  caret: number | null = null
): { editStart: number; deletedText: string; insertedText: string } {
  const maxShared = Math.min(previous.length, next.length);

  let commonPrefix = 0;
  while (
    commonPrefix < maxShared &&
    previous[commonPrefix] === next[commonPrefix]
  ) {
    commonPrefix++;
  }
  let commonSuffix = 0;
  while (
    commonSuffix < maxShared &&
    previous[previous.length - 1 - commonSuffix] ===
      next[next.length - 1 - commonSuffix]
  ) {
    commonSuffix++;
  }

  let prefix = commonPrefix;
  if (caret !== null && commonPrefix + commonSuffix > maxShared) {
    // The suffix that ends the inserted text at the caret, kept within the
    // range where both windows still hold.
    prefix = clamp(
      maxShared - next.length + caret,
      maxShared - commonSuffix,
      commonPrefix
    );
  }
  let suffix = Math.min(commonSuffix, maxShared - prefix);

  // The stores index code units, so a boundary inside a surrogate pair would
  // leave half a character on each side of the edit.
  while (prefix > 0 && !isCodePointBoundary(next, prefix)) {
    prefix--;
  }
  while (suffix > 0 && !isCodePointBoundary(next, next.length - suffix)) {
    suffix--;
  }

  return {
    editStart: prefix,
    deletedText: previous.slice(prefix, previous.length - suffix),
    insertedText: next.slice(prefix, next.length - suffix),
  };
}

// Start of the word before `position`: the whitespace immediately before it,
// then the run of non-whitespace before that. A line break bounds the scan,
// so one press never reaches onto the previous line.
function wordStartBefore(text: string, position: number): number {
  let index = position;
  while (index > 0 && isInlineWhitespace(text[index - 1]!)) {
    index--;
  }
  while (index > 0 && isWordCharacter(text[index - 1]!)) {
    index--;
  }
  return index;
}

function wordEndAfter(text: string, position: number): number {
  let index = position;
  while (index < text.length && isInlineWhitespace(text[index]!)) {
    index++;
  }
  while (index < text.length && isWordCharacter(text[index]!)) {
    index++;
  }
  return index;
}

function lineStartBefore(text: string, position: number): number {
  return text.lastIndexOf('\n', position - 1) + 1;
}

function lineEndAfter(text: string, position: number): number {
  const next = text.indexOf('\n', position);
  return next === -1 ? text.length : next;
}

function isInlineWhitespace(char: string): boolean {
  return char !== '\n' && isWhitespace(char);
}

function isWordCharacter(char: string): boolean {
  return char !== '\n' && !isWhitespace(char);
}
