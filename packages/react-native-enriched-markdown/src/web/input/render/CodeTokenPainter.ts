import {
  highlightOrLoad,
  SYNTAX_TOKEN_KEYS,
  type HighlightTokens,
} from '../../codeHighlight';
import type { SyntaxToken } from '../../../syntaxColorDefaults';
import { codeLanguageOf } from '../model/blocks';
import type { DomRenderer } from './DomRenderer';

interface LineToken {
  type: number;
  start: number;
  end: number;
}

interface PaintedToken {
  type: number;
  range: Range;
}

export const codeTokenHighlight = (token: SyntaxToken) => `enrm-code-${token}`;

// Colors the code lines through the CSS Custom Highlight API, which paints
// ranges without adding elements: the caret and the IME sit in these nodes.
// Where the browser has no such API, code stays in one color.
export class CodeTokenPainter {
  private readonly root: HTMLElement;
  private readonly renderer: DomRenderer;
  private painted = new Map<HTMLElement, PaintedToken[]>();
  private tokens = new Map<string, HighlightTokens>();

  constructor(root: HTMLElement, renderer: DomRenderer) {
    this.root = root;
    this.renderer = renderer;
  }

  paint(): void {
    if (this.highlightRegistry === undefined) {
      return;
    }
    const stale = this.painted;
    const previousTokens = this.tokens;
    this.painted = new Map();
    this.tokens = new Map();

    const { paragraphs } = this.renderer;
    let first = 0;
    while (first < paragraphs.length) {
      let end = first;
      while (paragraphs[end]?.blockType === 'code-block') end++;
      if (end > first) this.paintBlock(first, end, stale, previousTokens);
      first = end + 1;
    }
    stale.forEach((line) => this.erase(line));
  }

  forgetTokens(): void {
    this.tokens = new Map();
  }

  clear(): void {
    this.painted.forEach((line) => this.erase(line));
    this.painted = new Map();
    this.tokens = new Map();
  }

  private paintBlock(
    first: number,
    end: number,
    stale: Map<HTMLElement, PaintedToken[]>,
    previousTokens: ReadonlyMap<string, HighlightTokens>
  ): void {
    const lines = this.renderer.paragraphs.slice(first, end);
    const language = codeLanguageOf(lines);
    if (language === '') {
      return;
    }
    const code = lines.map((line) => line.text).join('\n');
    const key = `${language}\n${code}`;
    const tokens = previousTokens.get(key) ?? highlightOrLoad(code, language);
    if (tokens === null) {
      return;
    }
    this.tokens.set(key, tokens);
    let nextToken = 0;
    let lineStart = 0;
    lines.forEach(({ text }, index) => {
      const lineEnd = lineStart + text.length;
      while (tokens[nextToken + 1]! <= lineStart) nextToken += 3;
      const element = this.renderer.lineElement(first + index)!;
      this.paintLine(
        element,
        tokensInLine(tokens, nextToken, lineStart, lineEnd),
        stale.get(element) ?? []
      );
      stale.delete(element);
      lineStart = lineEnd + 1;
    });
  }

  private paintLine(
    element: HTMLElement,
    tokens: LineToken[],
    stale: PaintedToken[]
  ): void {
    const painted: PaintedToken[] = [];
    for (const { type, start, end } of tokens) {
      const bounds = textBounds(element, start, end);
      if (bounds === null) {
        continue;
      }
      const existing = stale[painted.length];
      if (existing?.type === type && sameBounds(existing.range, bounds)) {
        painted.push(existing);
        continue;
      }
      const range = this.root.ownerDocument.createRange();
      range.setStart(bounds.startContainer, bounds.startOffset);
      range.setEnd(bounds.endContainer, bounds.endOffset);
      this.highlightFor(type)?.add(range);
      painted.push({ type, range });
    }
    this.erase(stale.filter((token, index) => token !== painted[index]));
    this.painted.set(element, painted);
  }

  private erase(tokens: PaintedToken[]): void {
    for (const { type, range } of tokens) {
      this.highlightFor(type)?.delete(range);
    }
  }

  // One highlight per token type for the whole document, shared by its inputs.
  private highlightFor(type: number): Highlight | undefined {
    const registry = this.highlightRegistry;
    const token = SYNTAX_TOKEN_KEYS[type];
    if (registry === undefined || token === undefined) {
      return undefined;
    }
    const name = codeTokenHighlight(token);
    let highlight = registry.get(name);
    if (highlight === undefined) {
      highlight = new this.root.ownerDocument.defaultView!.Highlight();
      registry.set(name, highlight);
    }
    return highlight;
  }

  private get highlightRegistry(): HighlightRegistry | undefined {
    return this.root.ownerDocument.defaultView?.CSS?.highlights;
  }
}

function tokensInLine(
  tokens: HighlightTokens,
  from: number,
  lineStart: number,
  lineEnd: number
): LineToken[] {
  const inLine: LineToken[] = [];
  for (let i = from; i < tokens.length && tokens[i]! < lineEnd; i += 3) {
    inLine.push({
      type: tokens[i + 2]!,
      start: Math.max(tokens[i]!, lineStart) - lineStart,
      end: Math.min(tokens[i + 1]!, lineEnd) - lineStart,
    });
  }
  return inLine;
}

// Offsets [start, end) of a line as a range between its text nodes. An image
// is one character of the line and holds no text.
function textBounds(
  line: HTMLElement,
  start: number,
  end: number
): StaticRangeInit | null {
  let startNode: Text | null = null;
  let endNode: Text | null = null;
  let startOffset = 0;
  let endOffset = 0;
  let nodeStart = 0;
  for (const child of line.childNodes) {
    const node = child.firstChild as Text | null;
    const nodeEnd = nodeStart + (node?.length ?? 1);
    if (node !== null && end > nodeStart && start < nodeEnd) {
      if (startNode === null) {
        startNode = node;
        startOffset = Math.max(start - nodeStart, 0);
      }
      endNode = node;
      endOffset = Math.min(end, nodeEnd) - nodeStart;
    }
    nodeStart = nodeEnd;
  }
  return startNode === null || endNode === null
    ? null
    : {
        startContainer: startNode,
        startOffset,
        endContainer: endNode,
        endOffset,
      };
}

function sameBounds(range: Range, bounds: StaticRangeInit): boolean {
  return (
    range.startContainer === bounds.startContainer &&
    range.startOffset === bounds.startOffset &&
    range.endContainer === bounds.endContainer &&
    range.endOffset === bounds.endOffset
  );
}
