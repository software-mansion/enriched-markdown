import type {
  MarkdownStyle,
  MarkdownTextInputStyle,
} from 'react-native-enriched-markdown';

// A full default palette shared by the docs examples. Pass the current color
// scheme and spread the result into `markdownStyle`, then override just the
// elements you care about:
//
//   markdownStyle={{ ...defaultMarkdownStyle(isDark), h1: { color: '#57b495' } }}
//
// Overriding a key replaces that element's object, so spread the element too if
// you only want to change one field: `h1: { ...defaultMarkdownStyle(isDark).h1, color }`.
//
// Each page re-exports this through a colocated `theme.ts` so examples can
// `import { defaultMarkdownStyle } from './theme'`.
export function defaultMarkdownStyle(isDark: boolean): MarkdownStyle {
  const text = isDark ? '#e7eaf6' : '#232736';
  const muted = isDark ? '#aeb6d4' : '#5b6479';
  // Links, blockquote bar, and task accent. A touch darker in light mode so the
  // teal reads clearly on a light background; the lighter tone stays for dark.
  const accent = isDark ? '#57b495' : '#3f9e82';
  const codeText = isDark ? '#79d6c6' : '#0e7c6f';
  const codeBg = isDark ? '#1d322e' : '#e2f2ef';
  const codeBorder = isDark ? '#315049' : '#bfe3db';
  const surface = isDark ? '#25322d' : '#e6f4ee';
  const border = isDark ? '#3a4360' : '#d7dbe8';
  const highlightBg = isDark ? '#4a4327' : '#fdf3c9';

  return {
    paragraph: { fontSize: 16, color: text },
    h1: { fontSize: 28, color: text },
    h2: { fontSize: 22, color: text },
    h3: { fontSize: 20, color: text },
    h4: { fontSize: 18, color: text },
    h5: { fontSize: 16, color: text },
    h6: { fontSize: 14, color: muted },
    strong: { color: text },
    em: { color: text },
    // The underline decoration color defaults to a fixed dark value, so it
    // disappears on the dark card unless the palette drives it too.
    underline: { color: text },
    link: { color: accent },
    // Teal chip with a border only a shade off the background - defined but not
    // harsh. The web renderer always draws a 1px border, so borderColor must be
    // set explicitly (an unset value falls back to a contrasting color).
    code: { color: codeText, backgroundColor: codeBg, borderColor: codeBorder },
    codeBlock: {
      color: isDark ? text : '#e2e8f0',
      backgroundColor: isDark ? codeBg : '#1e293b',
      borderRadius: 8,
    },
    blockquote: {
      color: text,
      borderColor: accent,
      backgroundColor: surface,
      borderWidth: 4,
      gapWidth: 12,
      admonitions: isDark
        ? {
            note: { color: '#4493f8' },
            tip: { color: '#3fb950' },
            important: { color: '#ab7df8' },
            warning: { color: '#d29922' },
            caution: { color: '#f85149' },
          }
        : undefined,
    },
    list: { color: text },
    highlight: { color: text, backgroundColor: highlightBg },
    // Math defaults to a fixed dark color on a fixed light box, so drive both
    // from the palette to keep equations legible in dark mode.
    inlineMath: { color: text },
    math: { color: text, backgroundColor: surface },
    // Task lists default to a fixed black checked-item color (invisible on the
    // dark card) and an iOS-blue checkbox, so drive them from the palette:
    // the accent fill matches links, checked text dims like a completed item.
    taskList: {
      checkedColor: accent,
      checkedTextColor: muted,
      checkedStrikethrough: true,
      borderColor: muted,
      checkmarkColor: '#ffffff',
    },
    spoiler: { color: isDark ? '#8a93b5' : '#374151' },
    thematicBreak: { color: border },
    table: {
      color: text,
      borderColor: border,
      borderRadius: 8,
      headerBackgroundColor: surface,
    },
  };
}

// The editor's counterpart, for `EnrichedMarkdownTextInput` examples. Its
// `markdownStyle` covers only formatting, so the box itself - text color and
// background - comes from `defaultInputColors`, spread into `style`:
//
//   markdownStyle={defaultInputMarkdownStyle(isDark)}
//   style={{ ...styles.input, ...defaultInputColors(isDark) }}
//
// Both return the same object for a given scheme, so passing them inline does
// not hand the input a new style on every render.
const inputMarkdownStyles = {
  light: buildInputMarkdownStyle(false),
  dark: buildInputMarkdownStyle(true),
};

function buildInputMarkdownStyle(isDark: boolean): MarkdownTextInputStyle {
  const text = isDark ? '#e7eaf6' : '#232736';
  const muted = isDark ? '#aeb6d4' : '#5b6479';
  const accent = isDark ? '#57b495' : '#3f9e82';
  return {
    strong: { color: text },
    em: { color: text },
    link: { color: accent },
    spoiler: {
      color: text,
      backgroundColor: isDark ? '#3a4360' : '#d7dbe8',
    },
    h1: { color: text },
    h2: { color: text },
    h3: { color: text },
    h4: { color: text },
    h5: { color: text },
    h6: { color: muted },
    blockquote: {
      color: text,
      borderColor: accent,
      borderWidth: 4,
      gapWidth: 12,
    },
    codeBlock: {
      color: text,
      backgroundColor: isDark ? '#2a3147' : '#eceef5',
      borderColor: isDark ? '#3a4360' : '#d7dbe8',
    },
    taskList: {
      checkedColor: accent,
      checkedTextColor: muted,
      checkedStrikethrough: true,
      borderColor: muted,
    },
    table: {
      borderColor: isDark ? '#3a4360' : '#d7dbe8',
      headerBackgroundColor: isDark ? '#2a3147' : '#eceef5',
      headerTextColor: text,
    },
  };
}

export function defaultInputMarkdownStyle(
  isDark: boolean
): MarkdownTextInputStyle {
  return isDark ? inputMarkdownStyles.dark : inputMarkdownStyles.light;
}

const inputColors = {
  light: { color: '#232736', backgroundColor: '#eef0ff' },
  dark: { color: '#e7eaf6', backgroundColor: '#2a3045' },
};

export function defaultInputColors(isDark: boolean) {
  return isDark ? inputColors.dark : inputColors.light;
}
