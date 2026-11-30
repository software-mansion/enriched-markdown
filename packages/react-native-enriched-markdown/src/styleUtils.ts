import { Platform, processColor, type ColorValue } from 'react-native';
import type { MarkdownStyle } from './types/MarkdownStyle';
import { isDev } from './utils/isDev';

export const normalizeColor = (
  color: string | undefined
): ColorValue | undefined => {
  if (!color) return undefined;
  if (Platform.OS === 'web') return color;
  const processed = processColor(color);
  if (processed === null || processed === undefined) {
    if (isDev) {
      console.warn(
        `[MarkdownStyle] Ignoring invalid color value "${color}"; falling back to the default.`
      );
    }
    return undefined;
  }
  // What native color props take. Typed as `ColorValue` for callers; some
  // `react-native` type versions (react-native-web's among them) keep the
  // processed number out of that union.
  return processed as ColorValue;
};

export function mergeSubStyle<T extends Record<string, unknown>>(
  defaultStyle: T,
  userStyle?: Partial<T>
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

const TEXT_BLOCK_KEYS = [
  'paragraph',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'blockquote',
  'list',
] as const;

// mergeSubStyle keeps an explicit `undefined` (it clears defaults like fontWeight), but native
// needs a value for these, so `letterSpacing: token.letterSpacing` with no token means the default.
export function resolveTextBlockTypography(
  result: Record<string, unknown>,
  style: MarkdownStyle
): void {
  for (const key of TEXT_BLOCK_KEYS) {
    if (!style[key]) continue;
    const block = result[key] as {
      letterSpacing: unknown;
      lineHeightMode: unknown;
    };
    if (
      typeof block.letterSpacing !== 'number' ||
      !Number.isFinite(block.letterSpacing)
    ) {
      block.letterSpacing = 0;
    }
    if (block.lineHeightMode !== 'exact') {
      block.lineHeightMode = 'minimum';
    }
  }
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
