import type { StreamingEffectOptions } from '../streamingEffectOptions';
import { prefersReducedMotion } from './reducedMotion';
import {
  LOOK,
  StreamingEffectsCore,
  type CharacterRange,
  type EffectColor,
} from './streamingAnimationCore';
import { collectStreamingText, type TextPosition } from './streamingText';
import type { ASTNode } from './types';

const BLOCK_FADE = { duration: 200, easing: 'ease-in-out' };
const SETTLED_SECONDS_AGO = 1;

const START_SHARE: EffectColor = { r: 1, g: 0, b: 0, a: 1 };
const END_SHARE: EffectColor = { r: 0, g: 1, b: 0, a: 1 };

interface AnimatedSegment {
  effects: StreamingEffectsCore;
  length: number;
  animated: CharacterRange | null;
}

interface AnimatedElement extends TextPosition {
  effects: StreamingEffectsCore;
  isText: boolean;
}

interface CharacterLook {
  startShare: number;
  tintAmount: number;
  visibility: number;
}

const OWN_LOOK: CharacterLook = { startShare: 0, tintAmount: 0, visibility: 1 };

export type ElementRef = (element: HTMLElement | null) => void;

export interface TextFragment {
  offset: number;
  text: string;
  ref: ElementRef;
}

export interface StreamingState {
  streaming: boolean;
  showsOnlyFinishedBlocks: boolean;
  animation: StreamingEffectOptions;
}

export class StreamingAnimator {
  private ast: ASTNode | null = null;
  private animation: StreamingEffectOptions | null = null;
  private isAnimating = false;
  private isDisposed = false;
  private frame = 0;
  private animatedFrom = Number.POSITIVE_INFINITY;
  private version = 0;
  private arrivingRows = new Set<ASTNode>();
  private readonly segments = new Map<number, AnimatedSegment>();
  private readonly nodes = new Map<
    ASTNode,
    TextPosition & { segment: AnimatedSegment }
  >();
  private readonly elements = new Map<HTMLElement, AnimatedElement>();

  constructor(private readonly onSettled: () => void) {}

  update(
    ast: ASTNode,
    { streaming, showsOnlyFinishedBlocks, animation }: StreamingState
  ): void {
    const restarts = animation !== this.animation;
    if (ast === this.ast && !restarts) return;
    const previous = this.ast;
    this.ast = ast;
    this.animation = animation;
    const animates = animation.type !== 'none' && !prefersReducedMotion();
    const wasAnimating = this.isAnimating;
    this.isAnimating = animates && streaming;
    this.arrivingRows = collectArrivingRows(previous, ast);
    if (!animates || !(streaming || wasAnimating)) {
      this.clear();
      return;
    }
    if (!wasAnimating || restarts) {
      this.clear();
      if (previous) this.settleText(previous);
    }
    this.noteArrivals(ast, !streaming || showsOnlyFinishedBlocks);
    if (!streaming && !this.changesOverTime(now())) this.clear();
  }

  animationKey(block: number): number {
    return block >= this.animatedFrom ? this.version : 0;
  }

  fragments(node: ASTNode): TextFragment[] | null {
    const placed = this.nodes.get(node);
    const animated = placed?.segment.animated;
    if (!placed || !animated) return null;
    const { start, codeStart, segment } = placed;
    const { effects } = segment;
    const text = node.content ?? '';
    const first = Math.max(animated.start - start, 0);
    if (first >= text.length || start >= animated.start + animated.length) {
      return null;
    }
    const characters = segmentCharacters(text);
    const fragments: TextFragment[] = [];
    let offset = characters.containing(first)?.index ?? first;
    while (offset < text.length) {
      const lookEnd = effects.lookEnd(start + offset) - start;
      const last = characters.containing(lookEnd - 1);
      const end = last ? last.index + last.segment.length : lookEnd;
      fragments.push({
        offset,
        text: text.slice(offset, end),
        ref: this.attach({
          effects,
          start: start + offset,
          codeStart,
          isText: true,
        }),
      });
      offset = end;
    }
    return fragments;
  }

  object(node: ASTNode): ElementRef | undefined {
    const placed = this.nodes.get(node);
    const animated = placed?.segment.animated;
    if (!placed || !animated || !isWithin(animated, placed.start)) {
      return undefined;
    }
    return this.attach({
      effects: placed.segment.effects,
      start: placed.start,
      isText: false,
    });
  }

  readonly block: ElementRef = (element) => {
    if (!element || !this.isAnimating) return;
    element.animate?.([{ opacity: 0 }, { opacity: 1 }], BLOCK_FADE);
  };

  row(node: ASTNode): ElementRef | undefined {
    return this.arrivingRows.has(node) ? this.block : undefined;
  }

  mount(): () => void {
    if (this.isDisposed) {
      this.isDisposed = false;
      this.onSettled();
    }
    return () => this.dispose();
  }

  private dispose(): void {
    this.isDisposed = true;
    this.isAnimating = false;
    this.ast = null;
    this.clear();
  }

  private clear(): void {
    if (this.frame !== 0) cancelAnimationFrame(this.frame);
    this.frame = 0;
    this.segments.forEach(({ effects }) => effects.dispose());
    this.segments.clear();
    this.nodes.clear();
    this.animatedFrom = Number.POSITIVE_INFINITY;
    this.elements.forEach(({ isText }, element) => clearLook(element, isText));
  }

  private configure(effects: StreamingEffectsCore): void {
    if (!this.animation) return;
    const { type, duration, length, startColor } = this.animation;
    effects.configure({
      type,
      durationSeconds: duration / 1000,
      length,
      startColor: startColor ? START_SHARE : undefined,
      endColor: this.endColor() ? END_SHARE : undefined,
    });
  }

  private endColor(): string | undefined {
    const endColor = this.animation?.endColor;
    return endColor === 'transparent' ? undefined : endColor;
  }

  private segmentAt(firstBlock: number): AnimatedSegment {
    let segment = this.segments.get(firstBlock);
    if (!segment) {
      const effects = new StreamingEffectsCore();
      this.configure(effects);
      segment = { effects, length: 0, animated: null };
      this.segments.set(firstBlock, segment);
    }
    return segment;
  }

  private settleText(ast: ASTNode): void {
    const time = now() - SETTLED_SECONDS_AGO;
    for (const { firstBlock, text } of collectStreamingText(ast).segments) {
      const segment = this.segmentAt(firstBlock);
      segment.effects.noteArrival(text, text.length, text.length, time);
      segment.effects.finish(time);
      segment.length = text.length;
    }
  }

  private noteArrivals(ast: ASTNode, settlesEnd: boolean): void {
    const time = now();
    const { segments, endsWithText } = collectStreamingText(ast);
    const unused = new Set(this.segments.keys());
    this.nodes.clear();
    this.animatedFrom = Number.POSITIVE_INFINITY;
    this.version++;
    segments.forEach(({ firstBlock, text, positions }, index) => {
      unused.delete(firstBlock);
      const segment = this.segmentAt(firstBlock);
      const { effects } = segment;
      if (text.length !== segment.length) {
        effects.noteArrival(text, segment.length, text.length, time);
        segment.length = text.length;
      }
      const isEnd = endsWithText && index === segments.length - 1;
      if (!isEnd || settlesEnd) effects.finish(time);
      segment.animated = effects.animatedRange(time);
      if (!segment.animated) return;
      this.animatedFrom = Math.min(
        this.animatedFrom,
        blockAt(ast, firstBlock, positions, segment.animated.start)
      );
      positions.forEach((position, node) =>
        this.nodes.set(node, { ...position, segment })
      );
    });
    unused.forEach((firstBlock) => {
      this.segments.get(firstBlock)?.effects.dispose();
      this.segments.delete(firstBlock);
    });
  }

  private attach(animated: AnimatedElement): ElementRef {
    let attached: HTMLElement | null = null;
    return (instance) => {
      const element = instance?.style ? instance : null;
      if (element) {
        const time = now();
        this.elements.set(element, animated);
        this.paint(element, animated, time);
        this.run(time);
      } else if (attached) {
        this.elements.delete(attached);
        clearLook(attached, animated.isText);
      }
      attached = element;
    };
  }

  private changesOverTime(time: number): boolean {
    return [...this.segments.values()].some(({ effects }) =>
      effects.changesOverTime(time)
    );
  }

  private run(time: number): void {
    if (this.frame !== 0 || !this.changesOverTime(time)) return;
    this.frame = requestAnimationFrame(() => {
      this.frame = 0;
      const frameTime = now();
      this.elements.forEach((animated, element) =>
        this.paint(element, animated, frameTime)
      );
      this.run(frameTime);
      if (this.frame === 0 && !this.isAnimating) {
        this.clear();
        this.onSettled();
      }
    });
  }

  private paint(
    element: HTMLElement,
    { effects, start, codeStart, isText }: AnimatedElement,
    time: number
  ): void {
    const look = lookAt(effects, start, time);
    const behind =
      codeStart === undefined ? 1 : lookAt(effects, codeStart, time).visibility;
    const opacity = behind > 0 ? look.visibility / behind : 0;
    element.style.opacity = opacity < 1 ? String(opacity) : '';
    if (isText) element.style.color = this.colorOf(look);
  }

  private colorOf({ startShare, tintAmount }: CharacterLook): string {
    const startColor = this.animation?.startColor;
    const endColor = this.endColor();
    const tint =
      startColor && endColor
        ? mixColors(startColor, startShare, endColor)
        : (startColor ?? endColor);
    return tint && tintAmount > 0
      ? mixColors(tint, tintAmount, 'currentColor')
      : '';
  }
}

function blockAt(
  ast: ASTNode,
  firstBlock: number,
  positions: Map<ASTNode, TextPosition>,
  start: number
): number {
  const blocks = ast.children ?? [];
  let block = firstBlock;
  for (let index = firstBlock + 1; index < blocks.length; index++) {
    const position = positions.get(blocks[index]!);
    if (!position || position.start > start) break;
    block = index;
  }
  return block;
}

function collectArrivingRows(
  previous: ASTNode | null,
  ast: ASTNode
): Set<ASTNode> {
  const arriving = new Set<ASTNode>();
  ast.children?.forEach((table, index) => {
    const shown = previous?.children?.[index];
    if (table.type !== 'Table' || shown?.type !== 'Table') return;
    bodyRows(table)
      .slice(bodyRows(shown).length)
      .forEach((row) => arriving.add(row));
  });
  return arriving;
}

function bodyRows(table: ASTNode): ASTNode[] {
  const body = table.children?.find(({ type }) => type === 'TableBody');
  return body?.children ?? [];
}

function now(): number {
  return performance.now() / 1000;
}

function mixColors(color: string, share: number, other: string): string {
  return `color-mix(in srgb, ${color} ${share * 100}%, ${other})`;
}

function clearLook(element: HTMLElement, isText: boolean): void {
  element.style.opacity = '';
  if (isText) element.style.color = '';
}

function isWithin({ start, length }: CharacterRange, index: number): boolean {
  return index >= start && index < start + length;
}

function lookAt(
  effects: StreamingEffectsCore,
  index: number,
  time: number
): CharacterLook {
  const animated = effects.animatedRange(time);
  if (!animated || !isWithin(animated, index)) return OWN_LOOK;
  const look = effects.looks(index, 1, time);
  const tintAmount = look[LOOK.tintAmount]!;
  return {
    startShare: look[LOOK.red]!,
    tintAmount,
    visibility:
      (1 + (look[LOOK.alpha]! - 1) * tintAmount) * look[LOOK.opacity]!,
  };
}

let segmenter: Intl.Segmenter | undefined;

function segmentCharacters(text: string): Pick<Intl.Segments, 'containing'> {
  if (typeof Intl.Segmenter !== 'function') {
    return { containing: (index = 0) => codePointAt(text, index) };
  }
  segmenter ??= new Intl.Segmenter();
  return segmenter.segment(text);
}

function codePointAt(
  text: string,
  index: number
): Intl.SegmentData | undefined {
  if (index < 0 || index >= text.length) return undefined;
  const start =
    index > 0 && text.codePointAt(index - 1)! > 0xffff ? index - 1 : index;
  const segment = String.fromCodePoint(text.codePointAt(start)!);
  return { segment, index: start, input: text };
}
