import type { RangeBounds } from './rangeBounds';

// Canonical order for a run's style list, so equal style sets compare equal.
// It has to be total: a style missing here is filtered out of every run, so
// the union is derived from it.
export const INPUT_STYLE_TYPES = [
  'strong',
  'em',
  'underline',
  'strikethrough',
  'link',
  'spoiler',
  'image',
] as const;

export type InputStyleType = (typeof INPUT_STYLE_TYPES)[number];

// A style that can be armed at the caret. Not a link: a pending style has
// nowhere to keep a url, and `FormattingStore.addRange` takes the new range's
// url, so a pending `link` would strip the url from whatever it merged with.
// Android encodes the same exclusion when it seeds its pending styles.
export type PendingStyleType = (typeof TYPING_ATTRIBUTE_STYLES)[number];

export const IMAGE_PLACEHOLDER = '\uFFFC';

export const TYPING_ATTRIBUTE_STYLES = [
  'strong',
  'em',
  'underline',
  'strikethrough',
  'spoiler',
] as const;

export function isPendingStyle(type: InputStyleType): type is PendingStyleType {
  return (TYPING_ATTRIBUTE_STYLES as readonly InputStyleType[]).includes(type);
}

export interface FormattingRange extends RangeBounds {
  type: InputStyleType;
  url?: string;
  alt?: string;
}

export function createFormattingRange(
  type: InputStyleType,
  start: number,
  end: number,
  url?: string,
  alt?: string
): FormattingRange {
  const range: FormattingRange = { type, start, end };
  if (url !== undefined) {
    range.url = url;
  }
  if (alt !== undefined) {
    range.alt = alt;
  }
  return range;
}

export function createImageRange(
  position: number,
  url: string,
  alt: string
): FormattingRange {
  return { type: 'image', start: position, end: position + 1, url, alt };
}
