import { Platform, processColor, type ColorValue } from 'react-native';
import { isDev } from './utils/isDev';

// Native-only: imports `react-native`, so nothing in the web build may import
// this file. Shared helpers take it as a parameter (see `styleUtils.ts`).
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
