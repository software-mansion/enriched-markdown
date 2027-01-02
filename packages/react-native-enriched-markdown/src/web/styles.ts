import type { CSSProperties } from 'react';
import type {
  BlockTextAlign,
  LinkPillInternal,
} from '../types/MarkdownStyleInternal';
import type { MarkdownStyleInternal } from '../types/MarkdownStyle.web';
import {
  ENRM_CHECKMARK_COLOR_VAR,
  ENRM_CHECKMARK_SHAPE_VAR,
} from './globalStyles';
import { SYSTEM_FONT } from '../normalizeMarkdownStyle.web';
import { checkboxBorderWidth, checkmarkPolygon } from './taskCheckmark';

const normalizeFontFamily = (value: string): string | undefined =>
  value || undefined;

const VALID_FONT_WEIGHTS = new Set([
  'normal',
  'bold',
  'bolder',
  'lighter',
  '100',
  '200',
  '300',
  '400',
  '500',
  '600',
  '700',
  '800',
  '900',
]);

const normalizeFontWeight = (value: string): CSSProperties['fontWeight'] => {
  if (!value) return undefined;
  if (VALID_FONT_WEIGHTS.has(value))
    return value as CSSProperties['fontWeight'];
  return undefined;
};

const normalizeTextAlign = (
  value: BlockTextAlign
): CSSProperties['textAlign'] => (value === 'auto' ? undefined : value);

export const normalizeLineHeight = (value: number | string): string =>
  typeof value === 'string' ? value : `${value}px`;

// A multiple of the font size ('1.5', '1.5em', '150%') is written against
// `fontSize`: in `top` or `height`, or on an element with another font size,
// it would be invalid or mean another length.
function toCssLength(value: number | string, fontSize = '1em'): string {
  const [, multiple, unit] =
    /^\s*(\d*\.?\d+)(em|%)?\s*$/i.exec(normalizeLineHeight(value)) ?? [];
  if (!multiple) return normalizeLineHeight(value);
  const factor = Number(multiple) / (unit === '%' ? 100 : 1);
  return `${factor} * ${fontSize}`;
}

/** `lineHeight` raised to at least `minimum` px. */
export function raiseLineHeight(
  lineHeight: number | string,
  minimum: number,
  fontSize?: string
): number | string {
  if (typeof lineHeight !== 'string') return Math.max(lineHeight, minimum);
  const length = toCssLength(lineHeight, fontSize);
  return minimum > 0 ? `max(${length}, ${minimum}px)` : length;
}

/** A block's line height for use outside the block, where `em` is its parent's. */
export function lineHeightOutside(
  block: Pick<BaseBlock, 'fontSize' | 'lineHeight'>,
  minimum = 0
): number | string {
  return raiseLineHeight(
    block.lineHeight,
    minimum,
    toCssLength(block.fontSize)
  );
}

// 'default' is an AST sentinel for "unspecified column alignment"; it follows
// the cell's direction so RTL cells right-align.
function resolveColumnAlign(
  align: 'left' | 'center' | 'right' | 'default' | undefined
): 'left' | 'center' | 'right' | 'start' {
  if (align === 'center' || align === 'right' || align === 'left') return align;
  return 'start';
}

export function zeroTrailingMargins(
  style: MarkdownStyleInternal
): MarkdownStyleInternal {
  return {
    ...style,
    paragraph: { ...style.paragraph, marginBottom: 0 },
    h1: { ...style.h1, marginBottom: 0 },
    h2: { ...style.h2, marginBottom: 0 },
    h3: { ...style.h3, marginBottom: 0 },
    h4: { ...style.h4, marginBottom: 0 },
    h5: { ...style.h5, marginBottom: 0 },
    h6: { ...style.h6, marginBottom: 0 },
    blockquote: { ...style.blockquote, marginBottom: 0 },
    list: { ...style.list, marginBottom: 0 },
    codeBlock: { ...style.codeBlock, marginBottom: 0 },
    thematicBreak: { ...style.thematicBreak, marginBottom: 0 },
    image: { ...style.image, marginBottom: 0 },
    video: { ...style.video, marginBottom: 0 },
    math: { ...style.math, marginBottom: 0 },
    table: { ...style.table, marginBottom: 0 },
  };
}

type HeadingLevel = 'h1' | 'h2' | 'h3' | 'h4' | 'h5' | 'h6';

export function toHeadingLevel(level: string): HeadingLevel {
  const clamped = Math.max(1, Math.min(6, parseInt(level, 10) || 1));
  return `h${clamped}` as HeadingLevel;
}

type BaseBlock = Pick<
  MarkdownStyleInternal['paragraph'],
  | 'fontSize'
  | 'fontFamily'
  | 'fontWeight'
  | 'color'
  | 'lineHeight'
  | 'marginTop'
  | 'marginBottom'
  | 'textAlign'
>;

function baseBlock(block: BaseBlock): CSSProperties {
  return {
    fontSize: block.fontSize,
    fontFamily: normalizeFontFamily(block.fontFamily),
    fontWeight: normalizeFontWeight(block.fontWeight),
    color: block.color,
    lineHeight: normalizeLineHeight(block.lineHeight),
    marginTop: block.marginTop,
    marginBottom: block.marginBottom,
    textAlign: normalizeTextAlign(block.textAlign),
  };
}

function paragraphStyle(style: MarkdownStyleInternal): CSSProperties {
  return baseBlock(style.paragraph);
}

function paragraphInBlockquoteStyle(
  style: MarkdownStyleInternal
): CSSProperties {
  // Keep the paragraph's block margins so spacing between blocks inside a quote
  // matches the top-level document (e.g. the gap before a heading). The last
  // child's trailing margin is zeroed by a global blockquote :last-child rule
  // (see globalStyles), mirroring native's trailing-margin trim - the quote is a
  // flex-item BFC, so that margin would otherwise not collapse out of the box.
  return baseBlock(style.paragraph);
}

function headingStyle(
  style: MarkdownStyleInternal,
  level: string
): CSSProperties {
  return baseBlock(style[toHeadingLevel(level)]);
}

function blockquoteStyle(style: MarkdownStyleInternal): CSSProperties {
  const blockquote = style.blockquote;
  return {
    fontSize: blockquote.fontSize,
    fontFamily: normalizeFontFamily(blockquote.fontFamily),
    fontWeight: normalizeFontWeight(blockquote.fontWeight),
    color: blockquote.color,
    lineHeight: normalizeLineHeight(blockquote.lineHeight),
    marginTop: blockquote.marginTop,
    marginBottom: blockquote.marginBottom,
    marginInlineStart: 0, // reset UA default (40px in LTR, auto in RTL)
    marginInlineEnd: 0,
    paddingInlineStart: blockquote.gapWidth + blockquote.padding,
    paddingInlineEnd: blockquote.padding,
    paddingTop: blockquote.padding,
    paddingBottom: blockquote.padding,
    borderInlineStart: `${blockquote.borderWidth}px solid ${blockquote.borderColor}`,
    borderRadius: blockquote.borderRadius,
    backgroundColor: blockquote.backgroundColor,
  };
}

function listStyle(style: MarkdownStyleInternal): CSSProperties {
  const list = style.list;
  return {
    listStylePosition: 'outside',
    paddingInlineStart: 0,
    fontSize: list.fontSize,
    fontFamily: normalizeFontFamily(list.fontFamily),
    fontWeight: normalizeFontWeight(list.fontWeight),
    color: list.color,
    lineHeight: normalizeLineHeight(list.lineHeight),
    marginTop: list.marginTop,
    marginBottom: list.marginBottom,
  };
}

const CODE_BLOCK_HEADER_FONT_SCALE = 0.85;
const CODE_BLOCK_HEADER_FONT_WEIGHT = 500;
const CODE_BLOCK_HEADER_OPACITY = 0.6;
const CODE_BLOCK_HEADER_ICON_SCALE = 1.08;
const CODE_BLOCK_HEADER_DISABLED_OPACITY = 0.5;
export const CODE_BLOCK_HEADER_PRESSED_OPACITY = 0.2;
export const CODE_BLOCK_HEADER_RELEASE_MS = 400;
const CODE_BLOCK_HEADER_RELEASE_TRANSITION = `opacity ${CODE_BLOCK_HEADER_RELEASE_MS / 1000}s ease-out`;
const SYSTEM_FONT_LINE_HEIGHT = 1.2;
const CODE_BLOCK_DIVIDER_OPACITY = 0.2;

type CodeBlockMetrics = MarkdownStyleInternal['codeBlock'];

function codeBlockLabelLineHeight(codeBlock: CodeBlockMetrics): number {
  return Math.ceil(
    codeBlock.fontSize * CODE_BLOCK_HEADER_FONT_SCALE * SYSTEM_FONT_LINE_HEIGHT
  );
}

function codeBlockHeaderHeight(codeBlock: CodeBlockMetrics): number {
  return (
    codeBlock.padding +
    codeBlockLabelLineHeight(codeBlock) +
    codeBlockCodeGap(codeBlock)
  );
}

function codeBlockCodeGap(codeBlock: CodeBlockMetrics): number {
  return (codeBlock.padding + codeBlock.borderWidth) / 2;
}

function codeBlockStyle(style: MarkdownStyleInternal): CSSProperties {
  const codeBlock = style.codeBlock;
  return {
    backgroundColor: codeBlock.backgroundColor,
    border: `${codeBlock.borderWidth}px solid ${codeBlock.borderColor}`,
    borderRadius: codeBlock.borderRadius,
    marginTop: codeBlock.marginTop,
    marginBottom: codeBlock.marginBottom,
    minWidth: 0,
  };
}

function codeBlockHeaderStyle(style: MarkdownStyleInternal): CSSProperties {
  const codeBlock = style.codeBlock;
  return {
    display: 'flex',
    alignItems: 'center',
    boxSizing: 'border-box',
    height: codeBlockHeaderHeight(codeBlock),
    paddingLeft: codeBlock.padding,
    paddingRight: codeBlock.padding,
    paddingBottom: codeBlock.borderWidth,
  };
}

function codeBlockHeaderIconSize(codeBlock: CodeBlockMetrics): number {
  return Math.ceil(codeBlock.fontSize * CODE_BLOCK_HEADER_ICON_SCALE);
}

function codeBlockHeaderButtonSize(codeBlock: CodeBlockMetrics): number {
  return (
    codeBlock.borderWidth +
    codeBlock.padding +
    codeBlockLabelLineHeight(codeBlock)
  );
}

function codeBlockHeaderButtonsStyle(
  style: MarkdownStyleInternal
): CSSProperties {
  const codeBlock = style.codeBlock;
  return {
    display: 'flex',
    flex: 'none',
    marginLeft: 'auto',
    marginRight:
      (codeBlockHeaderIconSize(codeBlock) -
        codeBlockHeaderButtonSize(codeBlock)) /
      2,
  };
}

function codeBlockHeaderButtonStyle(
  style: MarkdownStyleInternal
): CSSProperties {
  const codeBlock = style.codeBlock;
  const size = codeBlockHeaderButtonSize(codeBlock);
  return {
    display: 'flex',
    alignItems: 'center',
    justifyContent: 'center',
    flex: 'none',
    width: size,
    height: size,
    padding: 0,
    border: 'none',
    background: 'none',
    color: codeBlock.color,
    cursor: 'pointer',
    transition: CODE_BLOCK_HEADER_RELEASE_TRANSITION,
  };
}

function codeBlockHeaderIconStyle(style: MarkdownStyleInternal): CSSProperties {
  const size = codeBlockHeaderIconSize(style.codeBlock);
  return { width: size, height: size };
}

function codeBlockLanguageStyle(style: MarkdownStyleInternal): CSSProperties {
  const codeBlock = style.codeBlock;
  return {
    minWidth: 0,
    overflow: 'hidden',
    textOverflow: 'ellipsis',
    whiteSpace: 'nowrap',
    fontFamily: SYSTEM_FONT,
    fontSize: codeBlock.fontSize * CODE_BLOCK_HEADER_FONT_SCALE,
    fontWeight: CODE_BLOCK_HEADER_FONT_WEIGHT,
    lineHeight: `${codeBlockLabelLineHeight(codeBlock)}px`,
    color: codeBlock.color,
    opacity: CODE_BLOCK_HEADER_OPACITY,
    userSelect: 'none',
  };
}

function codeBlockDividerStyle(style: MarkdownStyleInternal): CSSProperties {
  return {
    height: 1,
    marginBottom: -1,
    backgroundColor: style.codeBlock.color,
    opacity: CODE_BLOCK_DIVIDER_OPACITY,
  };
}

function codeBlockPreStyle(style: MarkdownStyleInternal): CSSProperties {
  const codeBlock = style.codeBlock;
  const innerRadius = Math.max(
    0,
    codeBlock.borderRadius - codeBlock.borderWidth
  );
  return {
    fontSize: codeBlock.fontSize,
    fontFamily: normalizeFontFamily(codeBlock.fontFamily),
    fontWeight: normalizeFontWeight(codeBlock.fontWeight),
    color: codeBlock.color,
    lineHeight: normalizeLineHeight(codeBlock.lineHeight),
    borderBottomLeftRadius: innerRadius,
    borderBottomRightRadius: innerRadius,
    padding: codeBlock.padding,
    paddingTop: codeBlockCodeGap(codeBlock),
    margin: 0,
    overflowX: 'auto',
    direction: 'ltr',
  };
}

function thematicBreakStyle(style: MarkdownStyleInternal): CSSProperties {
  const thematicBreak = style.thematicBreak;
  return {
    border: 'none', // reset UA borders on all sides before drawing only the top
    borderTop: `${thematicBreak.height}px solid ${thematicBreak.color}`,
    marginTop: thematicBreak.marginTop,
    marginBottom: thematicBreak.marginBottom,
    width: '100%', // <hr> as a flex item doesn't auto-stretch — must be explicit
  };
}

const RESIZE_MODE_TO_OBJECT_FIT: Record<
  Exclude<MarkdownStyleInternal['image']['resizeMode'], ''>,
  NonNullable<CSSProperties['objectFit']>
> = {
  contain: 'contain',
  cover: 'cover',
  stretch: 'fill',
  center: 'scale-down',
  none: 'none',
};

function imageStyle(style: MarkdownStyleInternal): CSSProperties {
  const image = style.image;
  const base: CSSProperties = {
    borderRadius: image.borderRadius,
    marginTop: image.marginTop,
    marginBottom: image.marginBottom,
    maxWidth: '100%',
    display: 'block',
  };

  // Sizing precedence: aspectRatio > maxHeight > height. resizeMode '' means
  // legacy sizing — emit today's exact CSS for backward compatibility.
  if (image.resizeMode === '') {
    return { ...base, height: image.height };
  }

  const objectFit = RESIZE_MODE_TO_OBJECT_FIT[image.resizeMode] ?? 'cover';

  if (image.aspectRatio > 0) {
    return {
      ...base,
      width: '100%',
      aspectRatio: image.aspectRatio,
      objectFit,
    };
  }

  if (image.maxHeight > 0) {
    return {
      ...base,
      width: '100%',
      height: 'auto',
      maxHeight: image.maxHeight,
      objectFit,
    };
  }

  return { ...base, width: '100%', height: image.height, objectFit };
}

function videoStyle(style: MarkdownStyleInternal): CSSProperties {
  const video = style.video;
  const base: CSSProperties = {
    width: '100%',
    maxWidth: '100%',
    display: 'block',
    borderRadius: video.borderRadius,
    backgroundColor: video.backgroundColor,
    marginTop: video.marginTop,
    marginBottom: video.marginBottom,
  };
  if (video.aspectRatio > 0) {
    base.aspectRatio = video.aspectRatio;
  }
  return base;
}

// Browsers without the `cap` would drop the whole declaration.
const SUPPORTS_CAP_UNIT =
  typeof CSS !== 'undefined' &&
  typeof CSS.supports === 'function' &&
  CSS.supports('vertical-align', '1cap');

function inlineImageStyle(style: MarkdownStyleInternal): CSSProperties {
  const size = style.inlineImage.size;
  return {
    width: size,
    height: size,
    objectFit: 'contain',
    // Centre on the cap height: lift the bottom edge to half the cap height
    // minus half the image. Without `cap`, the middle.
    verticalAlign: SUPPORTS_CAP_UNIT
      ? `calc(0.5cap - ${size / 2}px)`
      : 'middle',
    display: 'inline',
  };
}

function strongStyle(style: MarkdownStyleInternal): CSSProperties {
  const strong = style.strong;
  return {
    fontFamily: normalizeFontFamily(strong.fontFamily),
    fontWeight: normalizeFontWeight(strong.fontWeight) || 'bold',
    color: strong.color ?? style.paragraph.color,
  };
}

function emphasisStyle(style: MarkdownStyleInternal): CSSProperties {
  const emphasis = style.em;
  return {
    fontFamily: normalizeFontFamily(emphasis.fontFamily),
    fontStyle: emphasis.fontStyle || 'italic', // '' means "inherit default" → fall back to italic
    color: emphasis.color ?? style.paragraph.color,
  };
}

function codeStyle(style: MarkdownStyleInternal): CSSProperties {
  const code = style.code;
  return {
    fontFamily: normalizeFontFamily(code.fontFamily),
    fontSize: code.fontSize || undefined,
    color: code.color,
    backgroundColor: code.backgroundColor,
    border: `1px solid ${code.borderColor}`,
    borderRadius: 3,
    padding: '1px 4px',
    direction: 'ltr',
    unicodeBidi: 'embed',
  };
}

function linkStyle(style: MarkdownStyleInternal): CSSProperties {
  const link = style.link;
  return {
    color: link.color,
    fontFamily: normalizeFontFamily(link.fontFamily),
    textDecoration: link.underline ? 'underline' : 'none',
  };
}

/** Compiled variant regexes keyed by the normalized style object. Avoids recompiling on every link render. */
const _variantRegexCache = new WeakMap<
  MarkdownStyleInternal['linkVariants'],
  Array<RegExp | null>
>();

function getCompiledVariantRegexes(
  variants: MarkdownStyleInternal['linkVariants']
): Array<RegExp | null> {
  let compiled = _variantRegexCache.get(variants);
  if (!compiled) {
    compiled = variants.map((variant) => {
      try {
        return new RegExp(variant.pattern);
      } catch {
        return null;
      }
    });
    _variantRegexCache.set(variants, compiled);
  }
  return compiled;
}

/** The first (longest) `linkVariants` entry whose pattern matches `url`. */
export function linkVariantForUrl(
  style: MarkdownStyleInternal,
  url: string
): MarkdownStyleInternal['linkVariants'][number] | undefined {
  const compiledVariantRegexes = getCompiledVariantRegexes(style.linkVariants);
  const variantIndex = compiledVariantRegexes.findIndex(
    (regex) => regex !== null && regex.test(url)
  );
  return variantIndex !== -1 ? style.linkVariants[variantIndex] : undefined;
}

export function linkStyleForUrl(
  style: MarkdownStyleInternal,
  url: string
): CSSProperties {
  return linkStyleForVariant(linkVariantForUrl(style, url) ?? style.link);
}

/** The link style of a resolved variant, or of `style.link`. */
export function linkStyleForVariant(
  resolved: MarkdownStyleInternal['link']
): CSSProperties {
  const backgroundColor = resolved.backgroundColor;
  return {
    color: resolved.color,
    fontFamily: normalizeFontFamily(resolved.fontFamily),
    textDecoration: resolved.underline ? 'underline' : 'none',
    ...(backgroundColor && backgroundColor !== 'transparent'
      ? { backgroundColor }
      : undefined),
  };
}

/**
 * A pill is one inline box that never breaks across lines, like native. The
 * label truncates at the tail when `maxWidth` (or the line) is too narrow.
 *
 * Like native, the label sits on the text baseline and the box is the font's
 * height plus padding and border, whatever the paragraph's `lineHeight`. Only
 * the label takes part in baseline alignment (the icon is centered), so the
 * flex container's baseline is the label's.
 */
export function linkPillStyle(pill: LinkPillInternal): CSSProperties {
  return {
    display: 'inline-flex',
    alignItems: 'baseline',
    gap: '0.25em',
    maxWidth: pill.maxWidth > 0 ? `min(100%, ${pill.maxWidth}px)` : '100%',
    boxSizing: 'border-box',
    verticalAlign: 'baseline',
    lineHeight: 'normal',
    whiteSpace: 'nowrap',
    paddingInline: pill.paddingHorizontal,
    paddingBlock: pill.paddingVertical,
    borderRadius: pill.borderRadius,
    borderStyle: 'solid',
    borderWidth: pill.borderWidth,
    borderColor: pill.borderColor,
  };
}

export const linkPillLabelStyle: CSSProperties = {
  overflow: 'hidden',
  textOverflow: 'ellipsis',
  minWidth: 0,
};

/**
 * Icons are drawn at the label's font size. A tint keeps the image's alpha by
 * painting the color through the image as a mask, so it works for any source.
 */
export function linkPillIconStyle(
  iconUri: string,
  tintColor: string | undefined
): CSSProperties {
  const size: CSSProperties = {
    width: '1em',
    height: '1em',
    flexShrink: 0,
    alignSelf: 'center',
  };
  if (!tintColor) return { ...size, objectFit: 'contain' };
  // Percent-encode what would end or change a CSS string: quote, backslash, newlines.
  const cssUri = iconUri.replace(
    /["\\\n\r\f]/g,
    (c) => '%' + c.charCodeAt(0).toString(16).padStart(2, '0')
  );
  const mask = `url("${cssUri}") center / contain no-repeat`;
  return {
    ...size,
    display: 'inline-block',
    backgroundColor: tintColor,
    mask,
    WebkitMask: mask,
  };
}

function strikethroughStyle(style: MarkdownStyleInternal): CSSProperties {
  return {
    textDecorationLine: 'line-through',
    textDecorationColor: style.strikethrough.color,
  };
}

function underlineStyle(style: MarkdownStyleInternal): CSSProperties {
  return {
    textDecorationLine: 'underline',
    textDecorationColor: style.underline.color,
  };
}

function superscriptStyle(style: MarkdownStyleInternal): CSSProperties {
  const { fontScale, baselineOffsetScale } = style.superscript;
  return {
    fontSize: `${fontScale}em`,
    verticalAlign: `${baselineOffsetScale}em`,
    lineHeight: 0,
  };
}

function subscriptStyle(style: MarkdownStyleInternal): CSSProperties {
  const { fontScale, baselineOffsetScale } = style.subscript;
  return {
    fontSize: `${fontScale}em`,
    verticalAlign: `-${baselineOffsetScale}em`,
    lineHeight: 0,
  };
}

function highlightStyle(style: MarkdownStyleInternal): CSSProperties {
  return {
    backgroundColor: style.highlight.backgroundColor,
    color:
      style.highlight.color !== style.paragraph.color
        ? style.highlight.color
        : 'inherit',
  };
}

function spoilerStyle(style: MarkdownStyleInternal): CSSProperties {
  return {
    backgroundColor: style.spoiler.color,
    borderRadius: style.spoiler.solid.borderRadius,
    boxDecorationBreak: 'clone',
    WebkitBoxDecorationBreak: 'clone',
    cursor: 'pointer',
  };
}

function spoilerRevealedStyle(style: MarkdownStyleInternal): CSSProperties {
  return {
    backgroundColor: 'transparent',
    borderRadius: style.spoiler.solid.borderRadius,
    boxDecorationBreak: 'clone',
    WebkitBoxDecorationBreak: 'clone',
  };
}

function mathInlineStyle(style: MarkdownStyleInternal): CSSProperties {
  return { color: style.inlineMath.color };
}

function mathDisplayStyle(style: MarkdownStyleInternal): CSSProperties {
  const math = style.math;
  return {
    fontSize: math.fontSize,
    color: math.color,
    backgroundColor: math.backgroundColor,
    padding: math.padding,
    marginTop: math.marginTop,
    marginBottom: math.marginBottom,
    textAlign: normalizeTextAlign(math.textAlign),
    overflowX: 'auto',
  };
}

function tableStyle(style: MarkdownStyleInternal): CSSProperties {
  const table = style.table;
  return {
    borderCollapse: 'collapse',
    width: '100%',
    fontSize: table.fontSize,
    fontFamily: normalizeFontFamily(table.fontFamily),
    fontWeight: normalizeFontWeight(table.fontWeight),
    color: table.color,
    lineHeight: normalizeLineHeight(table.lineHeight),
    border: `${table.borderWidth}px solid ${table.borderColor}`,
  };
}

const MIN_LIST_GAP = 4;

export function listGap(style: MarkdownStyleInternal): number {
  return Math.max(style.list.gapWidth, MIN_LIST_GAP);
}

export function listItemStyle(
  style: MarkdownStyleInternal,
  isTask: boolean,
  isFirstChild: boolean,
  column: number
): CSSProperties {
  const { itemSpacing } = style.list;
  const marginTop = !isFirstChild && itemSpacing > 0 ? itemSpacing : undefined;
  if (isTask) {
    return { marginTop, listStyleType: 'none' };
  }
  return {
    marginTop,
    position: 'relative',
    marginInlineStart: column + listGap(style),
  };
}

export function listMarkerStyle(
  style: MarkdownStyleInternal,
  column: number,
  top: number | string = 0
): CSSProperties {
  return {
    position: 'absolute',
    top,
    insetInlineStart: -(column + listGap(style)),
    width: column,
    textAlign: 'end',
    userSelect: 'none',
  };
}

// Centers the marker's line on the first line of the block that leads the item.
function centeredMarkerTop(
  firstLineHeight: number | string,
  markerLineHeight: number | string,
  firstLineTop = 0
): number | string {
  if (
    typeof firstLineHeight === 'number' &&
    typeof markerLineHeight === 'number'
  ) {
    return firstLineTop + (firstLineHeight - markerLineHeight) / 2;
  }
  return `calc(${firstLineTop}px + (${normalizeLineHeight(firstLineHeight)} - ${normalizeLineHeight(markerLineHeight)}) / 2)`;
}

export function leadingCodeBlockMarkerTop(
  style: MarkdownStyleInternal,
  itemPillLineHeight: number
): number | string {
  const codeBlock = style.codeBlock;
  const codeTop =
    codeBlock.borderWidth +
    codeBlockHeaderHeight(codeBlock) +
    codeBlockCodeGap(codeBlock);
  return centeredMarkerTop(
    lineHeightOutside(codeBlock),
    raiseLineHeight(style.list.lineHeight, itemPillLineHeight),
    codeTop
  );
}

export function leadingHeadingMarkerTop(
  style: MarkdownStyleInternal,
  level: string,
  headingPillLineHeight: number,
  itemPillLineHeight: number
): number | string {
  return centeredMarkerTop(
    lineHeightOutside(style[toHeadingLevel(level)], headingPillLineHeight),
    raiseLineHeight(style.list.lineHeight, itemPillLineHeight)
  );
}

export const ORDERED_MARKER_NUMBER_STYLE: CSSProperties = { gridArea: '1 / 1' };

export const ORDERED_MARKER_SIZER_STYLE: CSSProperties = {
  gridArea: '1 / 1',
  visibility: 'hidden',
};

export function bulletStyle(
  style: MarkdownStyleInternal,
  depth: number
): CSSProperties {
  const { bulletSize: size, bulletColor: color } = style.list;
  const shape: CSSProperties =
    depth === 1
      ? {
          border: `${Math.min(size / 2, Math.max(1, size * 0.15))}px solid ${color}`,
        }
      : { backgroundColor: color, borderRadius: depth === 0 ? '50%' : 0 };
  return {
    display: 'inline-block',
    boxSizing: 'border-box',
    width: size,
    height: size,
    borderRadius: '50%',
    verticalAlign: 'middle',
    marginInlineEnd: -size / 2,
    marginTop: -size / 2,
    marginBottom: -size / 2,
    printColorAdjust: 'exact',
    WebkitPrintColorAdjust: 'exact',
    ...shape,
  };
}

export function orderedMarkerStyle(
  style: MarkdownStyleInternal
): CSSProperties {
  const list = style.list;
  return {
    display: 'inline-grid',
    justifyItems: 'end',
    fontVariantNumeric: 'tabular-nums',
    color: list.markerColor,
    fontWeight: normalizeFontWeight(list.markerFontWeight),
  };
}

export function checkedTaskTextStyle(
  style: MarkdownStyleInternal
): CSSProperties {
  const taskList = style.taskList;
  return {
    color: taskList.checkedTextColor || undefined,
    textDecorationLine: taskList.checkedStrikethrough
      ? 'line-through'
      : undefined,
  };
}

// Checkbox used when `enableTaskListItemToggle` is `false`. Pointer-inert so the
// browser paints no hover/active state on a checkbox that cannot be toggled.
export const TASK_CHECKBOX_INERT_STYLE: CSSProperties = {
  pointerEvents: 'none',
  cursor: 'default',
};

function taskCheckboxStyle(style: MarkdownStyleInternal): CSSProperties {
  const taskList = style.taskList;
  return {
    appearance: 'none',
    boxSizing: 'border-box',
    position: 'relative',
    width: taskList.checkboxSize,
    height: taskList.checkboxSize,
    borderRadius: taskList.checkboxBorderRadius,
    borderStyle: 'solid',
    borderWidth: checkboxBorderWidth(taskList.checkboxSize),
    borderColor: taskList.borderColor,
    backgroundColor: 'transparent',
    backgroundImage: 'none',
    printColorAdjust: 'exact',
    WebkitPrintColorAdjust: 'exact',
    marginInlineEnd: 6,
    verticalAlign: 'middle',
  };
}

function taskCheckboxCheckedStyle(style: MarkdownStyleInternal): CSSProperties {
  const { checkboxSize, checkedColor, checkmarkColor } = style.taskList;
  return {
    borderColor: 'transparent',
    backgroundColor: checkedColor,
    [ENRM_CHECKMARK_COLOR_VAR]: checkmarkColor,
    [ENRM_CHECKMARK_SHAPE_VAR]: checkmarkPolygon(checkboxSize),
  } as CSSProperties;
}

export function tableBodyRowStyle(
  style: MarkdownStyleInternal,
  rowIndex: number
): CSSProperties {
  const table = style.table;
  return {
    backgroundColor:
      rowIndex % 2 === 0
        ? table.rowEvenBackgroundColor
        : table.rowOddBackgroundColor,
  };
}

function tableWrapperStyle(style: MarkdownStyleInternal): CSSProperties {
  const table = style.table;
  const overhang = Math.max(table.horizontalOverflow, 0);
  return {
    overflowX: 'auto',
    overflowY: 'hidden',
    // Opt out of an `overflow-wrap: anywhere` set through `containerStyle`: it
    // would let the columns shrink below their words instead of the table
    // scrolling.
    overflowWrap: 'normal',
    marginTop: table.marginTop,
    marginBottom: table.marginBottom,
    ...(overhang > 0 && {
      marginInline: -overhang,
      paddingInline: overhang,
    }),
  };
}

function tableFrameStyle(style: MarkdownStyleInternal): CSSProperties {
  const table = style.table;
  const alignment: CSSProperties = table.align
    ? {
        marginLeft: table.align === 'left' ? 0 : 'auto',
        marginRight: table.align === 'right' ? 0 : 'auto',
      }
    : { minWidth: '100%' };
  return {
    width: 'fit-content',
    overflow: 'hidden',
    ...alignment,
    // borderRadius must live on the frame, not the <table> — border-collapse:
    // collapse causes browsers to ignore border-radius on the table element itself.
    borderRadius: table.borderRadius,
  };
}

function tableHeaderCellStyle(
  style: MarkdownStyleInternal,
  align: 'left' | 'center' | 'right' | 'default' | undefined
): CSSProperties {
  const table = style.table;
  return {
    backgroundColor: table.headerBackgroundColor,
    color: table.headerTextColor,
    fontFamily:
      normalizeFontFamily(table.headerFontFamily) ??
      normalizeFontFamily(table.fontFamily),
    fontWeight: 'bold',
    padding: `${table.cellPaddingVertical}px ${table.cellPaddingHorizontal}px`,
    border: `${table.borderWidth}px solid ${table.borderColor}`,
    textAlign: resolveColumnAlign(align),
  };
}

function tableCellStyle(
  style: MarkdownStyleInternal,
  align: 'left' | 'center' | 'right' | 'default' | undefined
): CSSProperties {
  const table = style.table;
  return {
    padding: `${table.cellPaddingVertical}px ${table.cellPaddingHorizontal}px`,
    border: `${table.borderWidth}px solid ${table.borderColor}`,
    textAlign: resolveColumnAlign(align),
  };
}

export const parseErrorFallbackStyle: CSSProperties = {
  whiteSpace: 'pre-wrap',
  margin: 0,
};

export interface Styles {
  paragraph: CSSProperties;
  paragraphInBlockquote: CSSProperties;
  h1: CSSProperties;
  h2: CSSProperties;
  h3: CSSProperties;
  h4: CSSProperties;
  h5: CSSProperties;
  h6: CSSProperties;
  blockquote: CSSProperties;
  list: CSSProperties;
  listNested: CSSProperties;
  codeBlock: CSSProperties;
  codeBlockHeader: CSSProperties;
  codeBlockLanguage: CSSProperties;
  codeBlockHeaderButtons: CSSProperties;
  codeBlockHeaderButton: CSSProperties;
  codeBlockHeaderButtonDisabled: CSSProperties;
  codeBlockHeaderButtonPressed: CSSProperties;
  codeBlockHeaderIcon: CSSProperties;
  codeBlockHeaderIconActive: CSSProperties;
  codeBlockDivider: CSSProperties;
  codeBlockPre: CSSProperties;
  codeBlockPreWrapped: CSSProperties;
  codeBlockFont: CSSProperties;
  thematicBreak: CSSProperties;
  image: CSSProperties;
  inlineImage: CSSProperties;
  strong: CSSProperties;
  emphasis: CSSProperties;
  code: CSSProperties;
  link: CSSProperties;
  strikethrough: CSSProperties;
  underline: CSSProperties;
  superscript: CSSProperties;
  subscript: CSSProperties;
  highlight: CSSProperties;
  spoiler: CSSProperties;
  spoilerRevealed: CSSProperties;
  mathInline: CSSProperties;
  mathDisplay: CSSProperties;
  table: CSSProperties;
  tableWrapper: CSSProperties;
  tableFrame: CSSProperties;
  tableHeaderCell: Record<ColumnAlign, CSSProperties>;
  tableCell: Record<ColumnAlign, CSSProperties>;
  taskCheckbox: CSSProperties;
  taskCheckboxChecked: CSSProperties;
  video: CSSProperties;
}

type ColumnAlign = 'left' | 'center' | 'right' | 'default';

const stylesStore = new WeakMap<MarkdownStyleInternal, Styles>();

export function buildStyles(style: MarkdownStyleInternal): Styles {
  const cached = stylesStore.get(style);
  if (cached) return cached;

  const codeBlockPre = codeBlockPreStyle(style);
  const codeBlockHeaderButton = codeBlockHeaderButtonStyle(style);
  const codeBlockHeaderIconActive = codeBlockHeaderIconStyle(style);
  const result: Styles = {
    paragraph: paragraphStyle(style),
    paragraphInBlockquote: paragraphInBlockquoteStyle(style),
    h1: headingStyle(style, '1'),
    h2: headingStyle(style, '2'),
    h3: headingStyle(style, '3'),
    h4: headingStyle(style, '4'),
    h5: headingStyle(style, '5'),
    h6: headingStyle(style, '6'),
    blockquote: blockquoteStyle(style),
    list: listStyle(style),
    listNested: {
      ...listStyle(style),
      // itemSpacing (not the list's outer margins) sets the gap above a
      // nested list, as on native.
      marginTop: Math.max(0, style.list.itemSpacing),
      marginBottom: 0,
    },
    codeBlock: codeBlockStyle(style),
    codeBlockHeader: codeBlockHeaderStyle(style),
    codeBlockLanguage: codeBlockLanguageStyle(style),
    codeBlockHeaderButtons: codeBlockHeaderButtonsStyle(style),
    codeBlockHeaderButton,
    codeBlockHeaderButtonDisabled: {
      ...codeBlockHeaderButton,
      cursor: 'default',
      opacity: CODE_BLOCK_HEADER_DISABLED_OPACITY,
    },
    codeBlockHeaderButtonPressed: {
      ...codeBlockHeaderButton,
      opacity: CODE_BLOCK_HEADER_PRESSED_OPACITY,
      transition: 'none',
    },
    codeBlockHeaderIcon: {
      ...codeBlockHeaderIconActive,
      opacity: CODE_BLOCK_HEADER_OPACITY,
    },
    codeBlockHeaderIconActive,
    codeBlockDivider: codeBlockDividerStyle(style),
    codeBlockPre,
    codeBlockPreWrapped: {
      ...codeBlockPre,
      whiteSpace: 'pre-wrap',
      overflowWrap: 'anywhere',
    },
    codeBlockFont: { fontFamily: codeBlockPre.fontFamily },
    thematicBreak: thematicBreakStyle(style),
    image: imageStyle(style),
    inlineImage: inlineImageStyle(style),
    strong: strongStyle(style),
    emphasis: emphasisStyle(style),
    code: codeStyle(style),
    link: linkStyle(style),
    strikethrough: strikethroughStyle(style),
    underline: underlineStyle(style),
    superscript: superscriptStyle(style),
    subscript: subscriptStyle(style),
    highlight: highlightStyle(style),
    spoiler: spoilerStyle(style),
    spoilerRevealed: spoilerRevealedStyle(style),
    mathInline: mathInlineStyle(style),
    mathDisplay: mathDisplayStyle(style),
    table: tableStyle(style),
    tableWrapper: tableWrapperStyle(style),
    tableFrame: tableFrameStyle(style),
    tableHeaderCell: {
      left: tableHeaderCellStyle(style, 'left'),
      center: tableHeaderCellStyle(style, 'center'),
      right: tableHeaderCellStyle(style, 'right'),
      default: tableHeaderCellStyle(style, 'default'),
    },
    tableCell: {
      left: tableCellStyle(style, 'left'),
      center: tableCellStyle(style, 'center'),
      right: tableCellStyle(style, 'right'),
      default: tableCellStyle(style, 'default'),
    },
    taskCheckbox: taskCheckboxStyle(style),
    taskCheckboxChecked: taskCheckboxCheckedStyle(style),
    video: videoStyle(style),
  };

  stylesStore.set(style, result);
  return result;
}
