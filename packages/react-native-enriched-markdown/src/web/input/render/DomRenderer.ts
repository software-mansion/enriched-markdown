import { LIST_ITEM_BLOCK_TYPES, admonitionTypeOf } from '../model/blocks';
import { TABLE_CELL_SEPARATOR } from '../model/tables';
import { hasStrongChar } from '../../utils';
import {
  sameRunStyle,
  type ParagraphProjection,
  type Projection,
  type StyleRun,
} from './InputProjection';
import { isDev } from '../../../utils/isDev';

const LOG_PREFIX = '[EnrichedMarkdown - DomRenderer]';

export const TIGHT_TABLES_ATTRIBUTE = 'data-tight-tables';

const LONG_WORD = /\S{21}/;

// The caret and IME sit in these nodes, so existing nodes are mutated rather
// than replaced; nodes are added or removed only when the paragraph/run
// structure changes.
//
// Lines are patched by reference through `lines`, not by position under the
// root, which an IME or an extension can change. A root that no longer
// matches `lines` is rebuilt.
export class DomRenderer {
  private readonly root: HTMLElement;
  // The projection the DOM currently shows, and `changedWindow`'s diff
  // baseline. Safe to hold by reference: projections are never mutated once
  // built (see `ParagraphProjection`), and a paragraph the next projection
  // kept is the same object, which is what makes the diff cheap.
  private renderedParagraphs: readonly ParagraphProjection[] = [];
  private renderedLineStarts: readonly number[] = [];
  private lines: HTMLElement[] = [];
  // Line element -> index into `lines`, so the mapper resolves a DOM point's
  // line in O(1) instead of counting siblings.
  private lineIndices = new WeakMap<Node, number>();
  // Lines something other than this renderer wrote into (an IME), patched on
  // the next render whether or not the model changed there.
  private readonly dirtyLines = new Set<HTMLElement>();
  private fittedWidth = -1;

  constructor(root: HTMLElement) {
    this.root = root;
    // A fresh renderer has rendered nothing; the root must reflect that.
    this.root.replaceChildren();
  }

  get hasDirtyLines(): boolean {
    return this.dirtyLines.size > 0;
  }

  get paragraphs(): readonly ParagraphProjection[] {
    return this.renderedParagraphs;
  }

  get lineCount(): number {
    return this.renderedParagraphs.length;
  }

  // Line offsets for the selection mapper, read straight off the baseline so
  // a binary search over them allocates nothing.
  lineStart(index: number): number {
    return this.renderedLineStarts[index] ?? 0;
  }

  lineEnd(index: number): number {
    const paragraph = this.renderedParagraphs[index];
    return paragraph === undefined
      ? 0
      : this.renderedLineStarts[index]! + paragraph.text.length;
  }

  lineElement(index: number): HTMLElement | undefined {
    return this.lines[index];
  }

  // -1 also for a line element that has since left the root.
  indexOfLine(node: Node): number {
    const index = this.lineIndices.get(node);
    return index !== undefined &&
      this.lines[index] === node &&
      node.parentNode === this.root
      ? index
      : -1;
  }

  markLinesDirty(from: number, to: number): void {
    for (let i = Math.max(from, 0); i <= to && i < this.lines.length; i++) {
      this.dirtyLines.add(this.lines[i]!);
    }
  }

  // For when something else has written into the rendered nodes - an IME
  // committing into an editor that went read-only mid-composition: the model
  // is unchanged, so an ordinary render finds nothing to patch.
  invalidate(): void {
    this.renderedParagraphs = [];
    this.renderedLineStarts = [];
    this.lines = [];
    this.lineIndices = new WeakMap();
    this.dirtyLines.clear();
    this.root.replaceChildren();
  }

  render(projection: Projection): void {
    try {
      this.patch(projection);
    } catch (error) {
      // A half-patched DOM whose cache still claims the pre-edit state is
      // unrecoverable: `changedWindow` would find no difference and patch
      // nothing, ever. Drop the cache and rebuild from an empty root, which
      // takes the all-inserts path and cannot hit a stale node.
      if (isDev) {
        console.error(`${LOG_PREFIX} Patch failed; rebuilding the DOM`, error);
      }
      this.invalidate();
      this.patch(projection);
    }
  }

  // Cells break inside words only when a table would otherwise be wider than
  // the input.
  fitTables(): void {
    const { root } = this;
    root.removeAttribute(TIGHT_TABLES_ATTRIBUTE);
    this.fittedWidth = root.clientWidth;
    root.toggleAttribute(
      TIGHT_TABLES_ATTRIBUTE,
      root.scrollWidth > this.fittedWidth &&
        this.renderedParagraphs.some(isRowParagraph)
    );
  }

  fitTablesToWidth(): void {
    if (this.root.clientWidth !== this.fittedWidth) {
      this.fitTables();
    }
  }

  private patch(projection: Projection): void {
    const { paragraphs } = projection;
    const document = this.root.ownerDocument;
    const window = changedWindow(this.renderedParagraphs, paragraphs);
    if (!this.linesIntact(window.start, window.stalePairs)) {
      this.invalidate();
      this.patch(projection);
      return;
    }
    const { start, stalePairs, freshPairs } = window;
    const changesRows =
      this.renderedParagraphs
        .slice(start, start + stalePairs)
        .some(isRowParagraph) ||
      paragraphs.slice(start, start + freshPairs).some(isRowParagraph);
    const patched = Math.min(stalePairs, freshPairs);
    const removed = stalePairs - patched;
    const inserted = freshPairs - patched;

    for (let i = 0; i < patched; i++) {
      patchParagraph(document, this.lines[start + i]!, paragraphs[start + i]!);
    }

    const spliceAt = start + patched;
    if (removed > 0 || inserted > 0) {
      for (let i = 0; i < removed; i++) {
        this.lines[spliceAt + i]!.remove();
      }
      // Built off-document and attached in one insert: an import adds every
      // line, and attaching each one to the live root costs per call.
      const fragment = document.createDocumentFragment();
      const fresh: HTMLElement[] = [];
      for (let i = 0; i < inserted; i++) {
        const line = createParagraph(document, paragraphs[spliceAt + i]!);
        fragment.appendChild(line);
        fresh.push(line);
      }
      this.root.insertBefore(fragment, this.lines[spliceAt + removed] ?? null);
      // Not `splice(..., ...fresh)`: an initial render inserts every line, and
      // spreading tens of thousands of arguments overflows the stack.
      this.lines = this.lines
        .slice(0, spliceAt)
        .concat(fresh, this.lines.slice(spliceAt + removed));
      // Equal counts shift nothing, so only the fresh lines need an index.
      const reindexTo =
        removed === inserted ? spliceAt + inserted : this.lines.length;
      for (let i = spliceAt; i < reindexTo; i++) {
        this.lineIndices.set(this.lines[i]!, i);
      }
    }

    this.renumberAfter(start + freshPairs, stalePairs - freshPairs, paragraphs);

    for (const line of this.dirtyLines) {
      const index = this.indexOfLine(line);
      if (index !== -1) {
        patchParagraph(document, line, paragraphs[index]!);
      }
    }
    this.dirtyLines.clear();

    this.renderedParagraphs = paragraphs;
    this.renderedLineStarts = projection.lineStarts;
    if (changesRows) {
      this.fitTables();
    }
  }

  // The window match ignores ordinals (Enter in a list would otherwise
  // shift every later number and send the whole list through the patch), so
  // the matched items after the window may still need a new `data-ordinal`.
  // Walks the list run from `from` until an unchanged top-level item: the
  // store's counters are back in step there, so nothing later differs.
  private renumberAfter(
    from: number,
    shift: number,
    paragraphs: readonly ParagraphProjection[]
  ): void {
    for (
      let i = from;
      i < paragraphs.length &&
      LIST_ITEM_BLOCK_TYPES.has(paragraphs[i]!.blockType);
      i++
    ) {
      const ordinal = ordinalAttribute(paragraphs[i]!);
      if (ordinal !== ordinalAttribute(this.renderedParagraphs[i + shift]!)) {
        setData(this.lines[i]!, 'ordinal', ordinal);
      } else if (paragraphs[i]!.level === 0) {
        break;
      }
    }
  }

  // Whether the patch can trust `lines`: the child count catches additions
  // and removals, and the patched window is checked for swapped lines. Not
  // a full walk, which would cost O(lines) per keystroke.
  private linesIntact(start: number, stalePairs: number): boolean {
    if (this.root.childNodes.length !== this.lines.length) {
      return false;
    }
    const end = Math.min(start + stalePairs, this.lines.length - 1);
    for (let i = start; i <= end; i++) {
      if (this.lines[i]!.parentNode !== this.root) {
        return false;
      }
    }
    for (const line of this.dirtyLines) {
      if (line.parentNode !== this.root && this.lineIndices.has(line)) {
        return false;
      }
    }
    return true;
  }
}

// An edit changes one contiguous window of paragraphs. Pairs the shared
// prefix and suffix (by content, not offsets) and returns the window between
// them: where it starts and how many old/new paragraphs fall inside.
function changedWindow(
  previous: readonly ParagraphProjection[],
  next: readonly ParagraphProjection[]
): { start: number; stalePairs: number; freshPairs: number } {
  const maxShared = Math.min(previous.length, next.length);

  let prefix = 0;
  while (
    prefix < maxShared &&
    sameParagraph(previous[prefix]!, next[prefix]!)
  ) {
    prefix++;
  }

  let suffix = 0;
  while (
    suffix < maxShared - prefix &&
    sameParagraph(
      previous[previous.length - 1 - suffix]!,
      next[next.length - 1 - suffix]!
    )
  ) {
    suffix++;
  }

  return {
    start: prefix,
    stalePairs: previous.length - prefix - suffix,
    freshPairs: next.length - prefix - suffix,
  };
}

function isRowParagraph(paragraph: ParagraphProjection): boolean {
  return paragraph.blockType === 'table-row';
}

// A paragraph the projector kept is the same object, so most lines match on
// identity alone.
function sameParagraph(
  previous: ParagraphProjection,
  next: ParagraphProjection
): boolean {
  if (previous === next) {
    return true;
  }
  return (
    previous.blockType === next.blockType &&
    previous.level === next.level &&
    previous.checked === next.checked &&
    previous.alignments === next.alignments &&
    previous.columns === next.columns &&
    previous.text === next.text &&
    previous.runs.length === next.runs.length &&
    previous.runs.every((run, i) => sameRun(run, next.runs[i]!))
  );
}

function sameRun(previous: StyleRun, next: StyleRun): boolean {
  return (
    sameRunStyle(previous, next.styles, next.url, next.image) &&
    previous.startInLine === next.startInLine &&
    previous.endInLine === next.endInLine
  );
}

export function classNameFor(styles: StyleRun['styles']): string {
  return styles.map((style) => `enrm-${style}`).join(' ');
}

function createParagraph(
  document: Document,
  paragraph: ParagraphProjection
): HTMLElement {
  const element = document.createElement('div');
  patchParagraph(document, element, paragraph);
  return element;
}

function patchParagraph(
  document: Document,
  element: HTMLElement,
  paragraph: ParagraphProjection
): void {
  patchBlockAttributes(element, paragraph);
  if (isRowParagraph(paragraph)) {
    patchTableRow(document, element, paragraph);
  } else {
    patchRuns(document, element, paragraph.text, paragraph.runs);
  }
}

// The classes of what a table row line holds. Each cell is an element with
// the cell's runs inside; the tab after a cell sits in a separator element
// that is not displayed, so the line's text is still the model's and the
// caret cannot land beside the tab. A row with fewer cells than its table
// has columns ends in fillers.
export const TABLE_CELL_CLASS = 'enrm-cell';
export const TABLE_CELL_SEPARATOR_CLASS = 'enrm-cell-separator';
export const TABLE_CELL_FILLER_CLASS = 'enrm-cell-filler';

type RowPart = 'cell' | 'separator' | 'filler';

const ROW_PART_CLASSES: Record<RowPart, string> = {
  cell: TABLE_CELL_CLASS,
  separator: TABLE_CELL_SEPARATOR_CLASS,
  filler: TABLE_CELL_FILLER_CLASS,
};

function isRowPart(node: Node | undefined, part: RowPart): node is HTMLElement {
  if (
    node === undefined ||
    node.nodeName !== 'SPAN' ||
    (node as Element).className !== ROW_PART_CLASSES[part]
  ) {
    return false;
  }
  switch (part) {
    case 'separator':
      return node.textContent === TABLE_CELL_SEPARATOR;
    case 'filler':
      return node.childNodes.length === 0;
    default:
      return true;
  }
}

export function isTableCell(node: Node): node is HTMLElement {
  return isRowPart(node, 'cell');
}

export function isTableCellSeparator(node: Node): node is HTMLElement {
  return isRowPart(node, 'separator');
}

function rowPartAt(
  document: Document,
  row: HTMLElement,
  index: number,
  part: RowPart
): HTMLElement {
  const existing = row.childNodes[index];
  if (isRowPart(existing, part)) {
    return existing;
  }
  const fresh = document.createElement('span');
  fresh.className = ROW_PART_CLASSES[part];
  if (part === 'separator') {
    fresh.appendChild(document.createTextNode(TABLE_CELL_SEPARATOR));
  } else if (part === 'filler') {
    fresh.contentEditable = 'false';
  }
  if (existing === undefined) {
    row.appendChild(fresh);
  } else {
    existing.replaceWith(fresh);
  }
  return fresh;
}

function patchTableRow(
  document: Document,
  row: HTMLElement,
  paragraph: ParagraphProjection
): void {
  const cells = paragraph.text.split(TABLE_CELL_SEPARATOR);
  let child = 0;
  let cellStart = 0;
  let nextRun = 0;
  cells.forEach((cellText, index) => {
    const cellEnd = cellStart + cellText.length;
    const runs: StyleRun[] = [];
    while (
      nextRun < paragraph.runs.length &&
      paragraph.runs[nextRun]!.startInLine < cellEnd
    ) {
      const run = paragraph.runs[nextRun]!;
      const startInLine = Math.max(run.startInLine, cellStart);
      const endInLine = Math.min(run.endInLine, cellEnd);
      if (startInLine < endInLine) {
        runs.push({ ...run, startInLine, endInLine });
      }
      if (run.endInLine > cellEnd) {
        break;
      }
      nextRun++;
    }
    const cell = rowPartAt(document, row, child++, 'cell');
    setData(cell, 'align', alignmentAttribute(paragraph.alignments[index]));
    setData(cell, 'longWord', LONG_WORD.test(cellText) ? '' : undefined);
    patchRuns(document, cell, paragraph.text, runs);
    if (index < cells.length - 1) {
      rowPartAt(document, row, child++, 'separator');
    }
    cellStart = cellEnd + 1;
  });
  for (let filler = cells.length; filler < paragraph.columns; filler++) {
    rowPartAt(document, row, child++, 'filler');
  }
  while (row.childNodes.length > child) {
    row.lastChild!.remove();
  }
}

function alignmentAttribute(code: string | undefined): string | undefined {
  return code === 'l' || code === 'c' || code === 'r' ? code : undefined;
}

function patchRuns(
  document: Document,
  element: HTMLElement,
  text: string,
  runs: readonly StyleRun[]
): void {
  if (runs.length === 0) {
    // The <br> gives an empty paragraph height and a caret spot.
    if (
      element.childNodes.length !== 1 ||
      element.firstChild!.nodeName !== 'BR'
    ) {
      element.replaceChildren(document.createElement('br'));
    }
    return;
  }

  // Drops the <br> a formerly empty line carried and anything an IME or a
  // browser extension left behind: a foreign node would break the index
  // correspondence the mapper reads positions through and send `patchRun` at
  // a node with no text child.
  for (const child of [...element.childNodes]) {
    if (!isReusableRun(child) && !isImageRun(child)) {
      child.remove();
    }
  }
  while (element.children.length > runs.length) {
    element.lastElementChild!.remove();
  }
  runs.forEach((run, index) => {
    const existing = element.children[index];
    if (existing === undefined) {
      element.appendChild(createRun(document, text, run));
    } else if (isImageRun(existing) !== (run.image !== undefined)) {
      existing.replaceWith(createRun(document, text, run));
    } else {
      patchRun(existing as HTMLElement, text, run);
    }
  });
}

const IMAGE_RUN_ATTRIBUTES: ReadonlySet<string> = new Set([
  'class',
  'data-url',
  'src',
  'alt',
  'draggable',
]);

export function isImageRun(node: Node): node is HTMLImageElement {
  if (node.nodeName !== 'IMG') {
    return false;
  }
  for (const { name } of (node as Element).attributes) {
    if (!IMAGE_RUN_ATTRIBUTES.has(name)) {
      return false;
    }
  }
  return true;
}

// A run span as `createRun` builds them: one text node, and only the
// attributes `patchRun` manages - an IME can leave an inline `style` behind.
export function isReusableRun(node: Node): boolean {
  if (
    node.nodeName !== 'SPAN' ||
    node.childNodes.length !== 1 ||
    node.firstChild!.nodeType !== Node.TEXT_NODE
  ) {
    return false;
  }
  for (const { name } of (node as Element).attributes) {
    if (name !== 'class' && name !== 'data-url') {
      return false;
    }
  }
  return true;
}

function patchBlockAttributes(
  element: HTMLElement,
  paragraph: ParagraphProjection
): void {
  const isListItem = LIST_ITEM_BLOCK_TYPES.has(paragraph.blockType);
  // Each line picks its direction from its first strong character, as on
  // native; a line with none gets `dir=""` and inherits the input's direction
  // (`auto` would resolve it to LTR). Set on patch too, since a line the
  // browser split off may be reused.
  const dir = hasStrongChar(paragraph.text) ? 'auto' : '';
  if (element.getAttribute('dir') !== dir) element.dir = dir;
  setData(
    element,
    'block',
    paragraph.blockType === 'paragraph' ? undefined : paragraph.blockType
  );
  setData(element, 'depth', isListItem ? String(paragraph.level) : undefined);
  setData(
    element,
    'admonition',
    paragraph.blockType === 'admonition'
      ? admonitionTypeOf(paragraph.level)
      : undefined
  );
  setData(element, 'ordinal', ordinalAttribute(paragraph));
  setData(element, 'checked', paragraph.checked ? '' : undefined);
}

// Only ordered items show their ordinal; the store numbers bullets too.
function ordinalAttribute(paragraph: ParagraphProjection): string | undefined {
  return paragraph.blockType === 'ordered-list-item'
    ? String(paragraph.ordinal)
    : undefined;
}

function setData(
  element: HTMLElement,
  key: string,
  value: string | undefined
): void {
  if (value === undefined) {
    if (element.dataset[key] !== undefined) delete element.dataset[key];
  } else if (element.dataset[key] !== value) {
    element.dataset[key] = value;
  }
}

function createRun(
  document: Document,
  lineText: string,
  run: StyleRun
): HTMLElement {
  if (run.image !== undefined) {
    const image = document.createElement('img');
    image.draggable = false;
    patchRun(image, lineText, run);
    return image;
  }
  const span = document.createElement('span');
  span.appendChild(document.createTextNode(''));
  patchRun(span, lineText, run);
  return span;
}

function patchRun(span: HTMLElement, lineText: string, run: StyleRun): void {
  const className = classNameFor(run.styles);
  if (span.className !== className) {
    span.className = className;
  }
  setData(span, 'url', run.url);
  if (run.image !== undefined) {
    if (span.getAttribute('src') !== run.image.url) {
      span.setAttribute('src', run.image.url);
    }
    if (span.getAttribute('alt') !== run.image.alt) {
      span.setAttribute('alt', run.image.alt);
    }
    return;
  }

  const content = lineText.slice(run.startInLine, run.endInLine);
  const textNode = span.firstChild as Text;
  const current = textNode.data;
  if (current !== content) {
    replaceChangedData(textNode, current, content);
  }
}

// `replaceData` over the changed window, not a `nodeValue` assignment, which
// collapses a live caret to 0 and drops Blink's spellcheck markers.
function replaceChangedData(node: Text, current: string, next: string): void {
  const maxShared = Math.min(current.length, next.length);
  let prefix = 0;
  while (prefix < maxShared && current[prefix] === next[prefix]) {
    prefix++;
  }
  let suffix = 0;
  while (
    suffix < maxShared - prefix &&
    current[current.length - 1 - suffix] === next[next.length - 1 - suffix]
  ) {
    suffix++;
  }
  node.replaceData(
    prefix,
    current.length - prefix - suffix,
    next.slice(prefix, next.length - suffix)
  );
}
