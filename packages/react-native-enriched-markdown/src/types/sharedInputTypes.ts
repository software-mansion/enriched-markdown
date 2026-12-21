import type { StyleState } from './MarkdownTextInputInstance';

// Public input types with no `react-native` dependency, so the web entry can
// export them too. The event payloads mirror the codegen ones in
// `EnrichedMarkdownTextInputNativeComponent.ts` (`Int32` is `number`);
// `__tests__/shared-public-types.test.ts` keeps the two in sync.

export interface ContextMenuItem {
  text: string;
  onPress: (event: {
    text: string;
    selection: { start: number; end: number };
    styleState: StyleState;
  }) => void;
  icon?: string;
  visible?: boolean;
}

/**
 * Per-item shape: `{ enabled }` toggles visibility, `label` overrides the
 * English default. Wire `label` to your i18n library to localize the menu.
 */
type MenuItem = { enabled?: boolean; label?: string };

export interface InputSelectionMenuConfig {
  /**
   * The built-in "Format" submenu (Bold, Italic, Underline, etc.) in the
   * text selection context menu. `label` overrides the submenu title.
   * @default { enabled: true, label: "Format" }
   */
  format?: MenuItem;
  /**
   * The built-in "Copy as Markdown" action in the text selection context
   * menu. `label` overrides the action title.
   * @default { enabled: true, label: "Copy as Markdown" }
   */
  copyAsMarkdown?: MenuItem;
}

/** Controls the individual items inside the Format submenu. */
export interface FormatMenuConfig {
  /** @default { enabled: true, label: "Bold" } */
  bold?: MenuItem;
  /** @default { enabled: true, label: "Italic" } */
  italic?: MenuItem;
  /** @default { enabled: true, label: "Underline" } */
  underline?: MenuItem;
  /** @default { enabled: true, label: "Strikethrough" } */
  strikethrough?: MenuItem;
  /** @default { enabled: true, label: "Spoiler" } */
  spoiler?: MenuItem;
  /** @default { enabled: true, label: "Link" } */
  link?: MenuItem;
}

/**
 * Which typed markdown block prefixes convert into blocks. An omitted key is
 * off, so `{ heading: true }` enables headings and nothing else.
 */
export interface MarkdownShortcutsConfig {
  /** `#`–`######` + space. @default false */
  heading?: boolean;
  /** `-`/`*`/`+` + space. @default false */
  unorderedList?: boolean;
  /** `1.` or `1)` + space. @default false */
  orderedList?: boolean;
  /** `>` + space. @default false */
  blockquote?: boolean;
  /**
   * `[!NOTE]`, `[!TIP]`, `[!IMPORTANT]`, `[!WARNING]` or `[!CAUTION]` + space
   * on a quote line, also after a quote's `>`. @default false
   */
  admonition?: boolean;
  /** Three backticks + space. @default false */
  codeBlock?: boolean;
  /** `[ ]`, `[]`, `[x]` or `[X]` + space, also after a bullet's `-`. @default false */
  taskList?: boolean;
}

export interface OnKeyPressEvent {
  key: string;
}

export interface OnLinkDetected {
  text: string;
  url: string;
  start: number;
  end: number;
}

export interface OnStartMentionEvent {
  indicator: string;
}

export interface OnChangeMentionEvent {
  indicator: string;
  text: string;
}

export interface OnEndMentionEvent {
  indicator: string;
}
