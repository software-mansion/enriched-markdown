import type { MarkdownStyle } from './types/MarkdownStyle';

// No `react-native` import here: the web build shares this file. Native color
// processing lives in `normalizeColor.ts` and is passed in by the native callers.

/**
 * Turns a user color string into the value the renderer takes (a processed
 * native color, or a CSS string on web); undefined when missing or invalid.
 */
export type ColorNormalizer<Color = unknown> = (
  color: string | undefined
) => Color | undefined;

/** Web colors are CSS strings, used as written. */
export const passthroughColor: ColorNormalizer<string> = (color) =>
  color || undefined;

export function mergeSubStyle<T extends Record<string, unknown>>(
  defaultStyle: T,
  userStyle: Partial<T> | undefined,
  normalizeColor: ColorNormalizer
): T {
  if (!userStyle) return defaultStyle;
  const result: Record<string, unknown> = { ...defaultStyle, ...userStyle };
  for (const key in result) {
    const defaultValue = defaultStyle[key];
    const userValue = userStyle[key];
    if (
      typeof defaultValue === 'object' &&
      defaultValue !== null &&
      !Array.isArray(defaultValue) &&
      typeof userValue === 'object' &&
      userValue !== null &&
      !Array.isArray(userValue)
    ) {
      result[key] = {
        ...(defaultValue as Record<string, unknown>),
        ...(userValue as Record<string, unknown>),
      };
    }
    if (key.toLowerCase().includes('color')) {
      const value = result[key];
      if (typeof value === 'string') {
        result[key] = normalizeColor(value) ?? defaultValue;
      } else if (value === undefined || value === null) {
        result[key] = defaultValue;
      }
    }
  }
  return result as T;
}

// Sub-styles nest (linkVariants -> variant -> pill), so compare structurally all the way down.
function isSubStyleEqual(
  a: Record<string, unknown>,
  b: Record<string, unknown>
): boolean {
  const keys = Object.keys(a);
  if (keys.length !== Object.keys(b).length) return false;
  for (const key of keys) {
    // `{ pill: undefined }` and `{ inlineIcon: {...} }` have as many keys, so check each is in both.
    if (!(key in b)) return false;
    const valueA = a[key];
    const valueB = b[key];
    if (valueA === valueB) continue;
    if (
      typeof valueA === 'object' &&
      valueA !== null &&
      typeof valueB === 'object' &&
      valueB !== null &&
      isSubStyleEqual(
        valueA as Record<string, unknown>,
        valueB as Record<string, unknown>
      )
    ) {
      continue;
    }
    return false;
  }
  return true;
}

export function isStyleEqual(
  a: MarkdownStyle,
  b: MarkdownStyle,
  referenceKeys: readonly string[]
): boolean {
  for (const key of referenceKeys) {
    const subA = a[key as keyof MarkdownStyle];
    const subB = b[key as keyof MarkdownStyle];
    if (subA === subB) continue;
    if (!subA || !subB) return false;
    if (
      !isSubStyleEqual(
        subA as Record<string, unknown>,
        subB as Record<string, unknown>
      )
    ) {
      return false;
    }
  }
  return true;
}
