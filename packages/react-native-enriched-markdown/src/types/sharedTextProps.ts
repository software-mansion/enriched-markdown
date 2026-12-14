import type { LinkPressEvent } from './events';

// Public text-component types with no `react-native` dependency, so the web
// entry can export them too. Colors are a type parameter: the native entry
// instantiates them with React Native's `ColorValue`, web with CSS strings.

/**
 * An item of a link's long-press menu. `text` identifies the item, so it must be
 * unique within one pattern.
 */
export interface LinkContextMenuItem {
  text: string;
  /** SF Symbol name, as in `contextMenuItems`. */
  icon?: string;
  visible?: boolean;
  disabled?: boolean;
  destructive?: boolean;
  onPress: (event: LinkPressEvent) => void;
}

/**
 * Public context menu item. Each item includes a JS-side `onPress` callback
 * that is called when the user taps the item in the selection context menu.
 */
export interface ContextMenuItem {
  text: string;
  onPress: (event: {
    text: string;
    selection: { start: number; end: number };
  }) => void;
  icon?: string;
  visible?: boolean;
}

/**
 * Plural forms for the "Copy Image URL(s)" action, keyed by CLDR plural
 * category. The right form is chosen at runtime from the number of selected
 * images using `Intl.PluralRules` (resolved against the app's default locale).
 *
 * Each value is a template where the `{count}` token is replaced with the
 * number of selected images. Only `other` is required by CLDR; any category
 * left `undefined` falls back to `other`.
 *
 * @example
 * // Polish: one / few / many / other
 * pluralLabels: {
 *   one: 'Kopiuj adres URL obrazu',
 *   few: 'Kopiuj adresy URL {count} obrazów',
 *   many: 'Kopiuj adresy URL {count} obrazów',
 *   other: 'Kopiuj adresy URL {count} obrazu',
 * }
 */
export interface SelectionMenuPluralLabels {
  /**
   * Required base form. Any category left `undefined` falls back to `other`,
   * so the menu never shows the English default once `pluralLabels` is set.
   */
  other: string;
  zero?: string;
  one?: string;
  two?: string;
  few?: string;
  many?: string;
}

/**
 * Controls the built-in items added to the native text selection menu and
 * lets you localize their labels.
 *
 * Each item accepts an object: `{ enabled }` toggles visibility (the system
 * `copy` item can't be hidden — only relabeled) and `label` overrides the
 * English default. Wire `label` to your i18n library to match the rest of your
 * app's UI. Labels apply to the main text selection menu as well as the table
 * and math block copy menus.
 *
 * @platform ios, android, macos
 */
export interface SelectionMenuConfig {
  /**
   * The system "Copy" item. It can't be hidden — only its label is configurable.
   * @default { label: "Copy" }
   */
  copy?: { label?: string };
  /**
   * The built-in "Copy as Markdown" action for text selections.
   * @default { enabled: true, label: "Copy as Markdown" }
   */
  copyAsMarkdown?: { enabled?: boolean; label?: string };
  /**
   * The built-in "Copy Image URL" action, shown when the selection contains
   * images. `label` is used for a single image; `pluralLabels` provides the
   * forms for multiple images.
   * @default { enabled: true, label: "Copy Image URL" }
   */
  copyImageUrl?: {
    enabled?: boolean;
    label?: string;
    pluralLabels?: SelectionMenuPluralLabels;
  };
}

export interface StreamingConfig<Color = string> {
  /**
   * Controls how incomplete tables are handled during streaming.
   * - `'hidden'`: hide the entire table until it's complete.
   * - `'progressive'` (default): show the table row-by-row as rows complete.
   * Only effective while streaming (`streaming`, or a `stream` that hasn't
   * ended).
   * @default 'progressive'
   * @platform ios, android, web
   */
  tableMode?: 'hidden' | 'progressive';
  /**
   * Controls how a fenced code block whose closing fence has not arrived yet
   * is handled during streaming.
   * - `'hidden'`: hide the entire code block until its closing fence arrives.
   * - `'progressive'` (default): show the code as it streams in with its header
   *   visible but non-interactive (copying is disabled); syntax highlighting is
   *   deferred until the closing fence arrives, so it appears once atomically.
   * Only effective while streaming (`streaming`, or a `stream` that hasn't
   * ended).
   * @default 'progressive'
   * @platform ios, android, web
   */
  codeBlockMode?: 'hidden' | 'progressive';
  /**
   * Controls how a trailing image paragraph or video block is handled during
   * streaming. Applies to native images and to blocks drawn by `renderers`.
   * - `'hidden'`: hide the block until a blank line follows it, so it never
   *   appears before the chunk after it has arrived.
   * - `'progressive'` (default): show the block as soon as its syntax is
   *   complete (`)` for an image, `>` for a `<video>` tag); the partial line is
   *   hidden until then instead of rendering as text.
   * Only effective while streaming (`streaming`, or a `stream` that hasn't
   * ended).
   * @default 'progressive'
   * @platform ios, android, web
   */
  mediaMode?: 'hidden' | 'progressive';
  /**
   * How newly arrived content appears during streaming.
   * - `'fade'` (default): each new word fades in over 200 ms, new blocks and
   *   table rows fade in, and on iOS and Android a block drawn by `renderers`
   *   grows into place.
   * - `'gradient'`: the last 20 characters run from their own color to
   *   transparent, following the end of the text (see `StreamingGradient`).
   * - `'none'`: new content appears at once.
   * Only effective while streaming (`streaming`, or a `stream` that hasn't
   * ended). Reduce Motion turns it off, and on macOS new content appears at
   * once.
   * @default 'fade'
   * @platform ios, android, web
   */
  animation?: StreamingAnimation<Color>;
  /**
   * Reveals new text word by word at a steady pace instead of in the bursts
   * it arrives in: the view shows the text revealed so far, so its layout and
   * blocks grow with the words. Each chunk spreads over the time until the
   * next one, at most a second behind, and what is left shows within 200 ms
   * when the stream ends. Works with every `animation`. Only effective while
   * streaming (`streaming`, or a `stream` that hasn't ended).
   * @default false
   * @platform ios, android, web
   */
  smooth?: boolean;
}

/** `streamingConfig.animation`: a preset name, or a preset with its options. */
export type StreamingAnimation<Color = string> =
  | 'fade'
  | 'gradient'
  | 'none'
  | StreamingFade
  | StreamingGradient<Color>;

/** The `'fade'` animation with its options. */
export interface StreamingFade {
  type: 'fade';
  /**
   * How long a new word takes to appear, in milliseconds.
   * @default 200
   */
  duration?: number;
}

/** The `'gradient'` animation with its options. */
export interface StreamingGradient<Color = string> {
  type: 'gradient';
  /**
   * How many characters from the end the gradient covers.
   * @default 20
   */
  length?: number;
  /**
   * The color where the gradient starts (older characters). Unset keeps each
   * character's own color.
   */
  startColor?: Color;
  /**
   * The color of the newest character.
   * @default 'transparent'
   */
  endColor?: Color;
}
