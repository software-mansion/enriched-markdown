import type { MarkdownStyle as NativeMarkdownStyle } from './MarkdownStyle';
import type { MarkdownStyleInternal as NativeMarkdownStyleInternal } from './MarkdownStyleInternal';

type TextBlock =
  | 'paragraph'
  | 'h1'
  | 'h2'
  | 'h3'
  | 'h4'
  | 'h5'
  | 'h6'
  | 'blockquote'
  | 'list'
  | 'codeBlock'
  | 'table';

type WithCssLineHeight<Block> = {
  [Key in keyof Block]: Key extends 'lineHeight'
    ? Block[Key] | string
    : Block[Key];
};

type WithCssLineHeights<Style> = {
  [Key in keyof Style]: Key extends TextBlock
    ? WithCssLineHeight<Style[Key]>
    : Style[Key];
};

/**
 * On web a block's `lineHeight` is also a CSS length, percentage or multiple of
 * the font size, as a string: `'1.5rem'`, `'150%'` or `'1.5'`. A number is in
 * pixels, as on native.
 */
export type MarkdownStyle = WithCssLineHeights<NativeMarkdownStyle>;

export type MarkdownStyleInternal =
  WithCssLineHeights<NativeMarkdownStyleInternal>;
