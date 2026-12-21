import { useMemo } from 'react';
import type { ColorNormalizer } from './styleUtils';
import type { AdmonitionsStyle } from './types/MarkdownStyle';
import type {
  AdmonitionTitles,
  AdmonitionType,
} from './types/admonitionTitles';

export type { AdmonitionType };

// The five GitHub-flavored admonition/alert types, in the order md4c reports
// them (see MD_ADMONITION_TAGS). The `admonitionType` attribute emitted by the
// parser is always one of these lowercase strings.
export const ADMONITION_TYPES = [
  'note',
  'tip',
  'important',
  'warning',
  'caution',
] as const satisfies readonly AdmonitionType[];

export function toAdmonitionType(value: string): AdmonitionType {
  return (ADMONITION_TYPES as readonly string[]).includes(value)
    ? (value as AdmonitionType)
    : 'note';
}

export const DEFAULT_ADMONITION_TITLES: Readonly<
  Record<AdmonitionType, string>
> = Object.freeze({
  note: 'Note',
  tip: 'Tip',
  important: 'Important',
  warning: 'Warning',
  caution: 'Caution',
});

// GitHub alert palette. Each `color` tints the left accent bar, the title label
// and the icon for that type. Backgrounds default to transparent (no fill) per
// the issue; users opt into a tint via markdownStyle.blockquote.admonitions.
export const ADMONITION_COLOR_DEFAULTS: Record<AdmonitionType, string> = {
  note: '#0969DA',
  tip: '#1A7F37',
  important: '#8250DF',
  warning: '#9A6700',
  caution: '#CF222E',
};

export interface ResolvedAdmonitionColors<Color = string> {
  color: Color;
  backgroundColor: Color;
}

export type ResolvedAdmonitions<Color = string> = Record<
  AdmonitionType,
  ResolvedAdmonitionColors<Color>
>;

// Merge user overrides over the GitHub defaults and normalize every color, so
// native/web receive a complete, concrete per-type palette. Mirrors the
// linkVariants resolution: `color` falls back to the type default, and an empty
// or omitted `backgroundColor` resolves to transparent (drawn as no fill).
export function resolveAdmonitionColors<Color>(
  user: AdmonitionsStyle | undefined,
  normalizeColor: ColorNormalizer<Color>
): ResolvedAdmonitions<Color> {
  // Fixed, valid color strings, so the normalizer always returns a value.
  const constant = (color: string) => normalizeColor(color) as Color;
  const transparent = constant('transparent');
  const result = {} as ResolvedAdmonitions<Color>;
  for (const type of ADMONITION_TYPES) {
    const override = user?.[type];
    result[type] = {
      color:
        (override?.color ? normalizeColor(override.color) : undefined) ??
        constant(ADMONITION_COLOR_DEFAULTS[type]),
      backgroundColor: override?.backgroundColor
        ? (normalizeColor(override.backgroundColor) ?? transparent)
        : transparent,
    };
  }
  return result;
}

// The header draws one line, so line breaks in a title become spaces.
const LINE_BREAKS = /[\r\n\u0085\u2028\u2029]+/g;

export type ResolvedAdmonitionTitles = Readonly<Record<AdmonitionType, string>>;

// Every type's title, defaults filled in. Memoized on the strings, so an inline
// `admonitionTitles` literal is stable.
export function useAdmonitionTitles(
  titles: AdmonitionTitles | undefined
): ResolvedAdmonitionTitles {
  const note = titles?.note;
  const tip = titles?.tip;
  const important = titles?.important;
  const warning = titles?.warning;
  const caution = titles?.caution;
  return useMemo(() => {
    const given = { note, tip, important, warning, caution };
    const result = {} as Record<AdmonitionType, string>;
    for (const type of ADMONITION_TYPES) {
      result[type] = (given[type] ?? DEFAULT_ADMONITION_TITLES[type])
        .replace(LINE_BREAKS, ' ')
        .trim();
    }
    return Object.freeze(result);
  }, [note, tip, important, warning, caution]);
}
