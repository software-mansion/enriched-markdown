import type { AdmonitionsStyle, CodeBlockSyntaxColors } from './MarkdownStyle';

export interface LinkStyle {
  color?: string;
  underline?: boolean;
  backgroundColor?: string;
}

export interface HeadingStyle {
  fontSize?: number;
  fontWeight?: string;
  color?: string;
}

export interface MarkdownTextInputStyle {
  strong?: {
    color?: string;
  };
  em?: {
    color?: string;
  };
  link?: LinkStyle;
  linkVariants?: Record<string, LinkStyle>;
  spoiler?: {
    color?: string;
    backgroundColor?: string;
  };
  /**
   * Per-level heading styling for the editor, mirroring the readonly
   * renderer's `markdownStyle` h1..h6. Omitted levels fall back to defaults
   * (font sizes 30/24/20/18/16/14).
   */
  h1?: HeadingStyle;
  h2?: HeadingStyle;
  h3?: HeadingStyle;
  h4?: HeadingStyle;
  h5?: HeadingStyle;
  h6?: HeadingStyle;
  /** List styling shared by bullet and numbered lists. */
  list?: {
    /**
     * Vertical spacing (points) added above each list item so items read as
     * separate rows. iOS uses `paragraphSpacingBefore`; Android a `LineHeightSpan`.
     * @default 0
     */
    itemSpacing?: number;
  };
  /** Quote lines: the bar at their start and their text. */
  blockquote?: {
    /** @default '#D1D5DB' */
    borderColor?: string;
    /** @default 3 */
    borderWidth?: number;
    /** Space between the bar and the text. @default 16 */
    gapWidth?: number;
    /** @default '#4B5563' */
    color?: string;
    /**
     * Colors of admonitions by type. `color` tints the bar, the icon and the
     * title, and defaults to GitHub's alert colors. `backgroundColor` fills
     * the admonition and is transparent by default. Admonitions keep the
     * quote's `borderWidth`, `gapWidth` and text `color`.
     */
    admonitions?: AdmonitionsStyle;
  };
  /** Code blocks: the box behind their lines and their text. */
  codeBlock?: {
    /** @default '#F3F4F6' */
    color?: string;
    /** @default '#1F2937' */
    backgroundColor?: string;
    /** @default '#374151' */
    borderColor?: string;
    /** @default 1 */
    borderWidth?: number;
    /** @default 8 */
    borderRadius?: number;
    /** Space between the edge of the box and the text. @default 16 */
    padding?: number;
    /** Defaults to the platform's monospace font. */
    fontFamily?: string;
    /** @default 14 */
    fontSize?: number;
    /**
     * Colors of the syntax tokens in a code block with a language. An omitted
     * key falls back to the same palette as in `EnrichedMarkdownText`.
     */
    syntaxColors?: CodeBlockSyntaxColors;
  };
  /** Task list items: the checkbox in front of them and their text once ticked. */
  taskList?: {
    /** Fill of a ticked checkbox. @default '#2196F3' on Android, '#007AFF' elsewhere */
    checkedColor?: string;
    /** Border of an empty checkbox. @default '#9E9E9E' */
    borderColor?: string;
    /** @default '#FFFFFF' */
    checkmarkColor?: string;
    /** Width and height of the checkbox. @default 90% of the font size */
    checkboxSize?: number;
    /** @default 3 */
    checkboxBorderRadius?: number;
    /** Text color of a ticked item. Defaults to the text color. */
    checkedTextColor?: string;
    /** Strikes through the text of a ticked item. @default false */
    checkedStrikethrough?: boolean;
  };
  /** Tables: the grid lines, the header row and the space inside a cell. */
  table?: {
    /** @default '#E5E7EB' */
    borderColor?: string;
    /** @default 1 */
    borderWidth?: number;
    /** @default '#F3F4F6' */
    headerBackgroundColor?: string;
    /** Defaults to the text color. */
    headerTextColor?: string;
    /** @default 12 */
    cellPaddingHorizontal?: number;
    /** @default 8 */
    cellPaddingVertical?: number;
  };
  /** Images, drawn in the line of text. */
  inlineImage?: {
    /** Width and height of the box an image is fitted into. @default 20 */
    size?: number;
  };
}
