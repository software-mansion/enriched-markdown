import type { MarkdownStream } from '../markdownStream';
import type { AccessibilityLabels } from './AccessibilityLabels';
import type { AdmonitionTitles } from './admonitionTitles';
import type { LinkPillContent } from './linkPill';
import type { LinkRecognition } from './linkRecognition';
import type {
  MarkdownImageOccurrence,
  MarkdownImageSource,
  MarkdownLinkOccurrence,
  MarkdownRenderers,
} from './markdownBlocks';
import type { CSSProperties, HTMLAttributes } from 'react';
import type { MarkdownStyle, Md4cFlags } from './MarkdownStyle';
import type { StreamingConfig } from './sharedTextProps';
import type {
  LinkPressEvent,
  LinkLongPressEvent,
  ImagePressEvent,
  TaskListItemPressEvent,
  CodeBlockPressEvent,
  LatexErrorEvent,
  CopyPressEvent,
} from './events';

export interface EnrichedMarkdownTextProps extends Omit<
  HTMLAttributes<HTMLDivElement>,
  'style' | 'dir'
> {
  /**
   * Test identifier applied to the root element as `data-testid`.
   * @platform web
   */
  testID?: string;
  /**
   * Markdown content to render. Ignored while `stream` is set.
   * @platform ios, android, web
   */
  markdown?: string;
  /**
   * Markdown arriving in pieces, from `createMarkdownStream()`. Shown instead of
   * `markdown` and updated about every other frame without re-rendering your component.
   * @platform ios, android, web
   */
  stream?: MarkdownStream;
  /**
   * Set while `markdown` is still arriving (an LLM answer streaming in).
   * Incomplete syntax at the end is held back or repaired instead of rendering
   * as raw markdown, the same way as on iOS and Android. Set it back to `false`
   * when the stream ends: the final render shows everything. Without it, a
   * `stream` counts as streaming until it ends.
   * @default false
   * @platform ios, android, web
   */
  streaming?: boolean;
  /**
   * How incomplete blocks show while streaming and how new content appears.
   * @platform ios, android, web
   */
  streamingConfig?: StreamingConfig;
  /**
   * Called when the view stops streaming: once `streaming` turns `false` (or
   * the `stream` ends) and, with `smooth`, the last words have appeared. Fires
   * after the final render shows the whole text, once per stream, and not when
   * the view unmounts while streaming. If a new stream starts before that, it
   * fires right away with the handler passed for the stream that ended.
   * @platform ios, android, web
   */
  onStreamingEnd?: () => void;
  /**
   * Style configuration for markdown elements.
   * @platform ios, android, web
   */
  markdownStyle?: MarkdownStyle;
  /**
   * Style for the container view.
   * @platform ios, android, web
   */
  containerStyle?: CSSProperties;
  /**
   * MD4C parser flags configuration.
   * Controls how the markdown parser interprets certain syntax.
   * @platform ios, android, web
   */
  md4cFlags?: Md4cFlags;
  /**
   * Turns regex matches in plain text (`text`) and whole inline-code spans
   * (`inlineCode`) into links. The matched text is the URL; the source is unchanged.
   * @platform ios, android, web
   */
  linkRecognition?: LinkRecognition;
  /**
   * Label and icon for individual link pills, keyed by the exact link URL.
   * Applies only to links whose `markdownStyle.linkVariants` entry enables `pill`.
   * @platform ios, android, web
   */
  linkPillContent?: Record<string, LinkPillContent>;
  /**
   * Callback fired when a link is pressed.
   * Receives the link URL directly.
   * @platform ios, android, web
   */
  onLinkPress?: (event: LinkPressEvent) => void;
  /**
   * Callback fired when a link is long pressed.
   * Receives the link URL directly.
   * - iOS: When provided, automatically disables the system link preview
   *   (unless `enableLinkPreview` is explicitly set to `true`).
   * - Android: Handles long press gestures on links.
   * - Web: Mapped to the `contextmenu` event (right-click).
   * @platform ios, android, web
   */
  onLinkLongPress?: (event: LinkLongPressEvent) => void;
  /**
   * Callback fired when a rendered image is clicked or activated with the
   * keyboard (Enter/Space). Receives the image URL and its alt text (empty
   * string when the image has no alt text).
   *
   * Images that are also links keep link behavior and fire `onLinkPress`
   * instead, so a single activation never fires both. When set, images become
   * focusable and expose a button role for screen readers; when unset, images
   * stay non-interactive. The browser's right-click menu is preserved.
   * @platform ios, android, macos, web
   */
  onImagePress?: (event: ImagePressEvent) => void;
  /**
   * Callback fired when a task list checkbox is tapped.
   *
   * The checkbox is toggled on the native side automatically.
   * Receives the 0-based task index, the new checked state (after toggling),
   * and the item's plain text.
   *
   * Only fires when `flavor="github"` (GFM task lists require GitHub flavor).
   * @platform ios, android, web
   */
  onTaskListItemPress?: (event: TaskListItemPressEvent) => void;
  /**
   * Callback fired when a fenced code block is clicked. Receives the block's
   * `code` and `language`. The block is focusable and keyboard-activatable
   * (Enter/Space); clicking while text is selected does not fire.
   * @platform ios, android, web
   */
  onCodeBlockPress?: (event: CodeBlockPressEvent) => void;
  /**
   * Callback fired when KaTeX cannot render a math expression, or refuses a
   * command that needs trust, such as `\href`. Receives the raw LaTeX `source`
   * (no `$`/`$$` delimiters), KaTeX's error `message` and `displayMode`. The
   * expression still renders, as KaTeX's error output or its delimited source.
   *
   * De-duplicated per component instance (keyed by `displayMode` + `source`),
   * across `markdown` changes. Requires `md4cFlags.latexMath` (on
   * by default) and a registered KaTeX.
   * @platform ios, android, web
   */
  onLatexError?: (event: LatexErrorEvent) => void;
  /**
   * Callback fired when the header copy button of a fenced code block is
   * clicked. Receives the copied `code` and its `language`.
   * @platform ios, android, macos, web
   */
  onCopyPress?: (event: CopyPressEvent) => void;
  /**
   * Shows a line wrap toggle next to the copy button in each fenced code block
   * header. Set `false` to hide it. Every block starts unwrapped (horizontal
   * scroll) and toggles on its own. The state belongs to the block's position
   * in the document. It survives streaming appends and resets when the
   * markdown is replaced.
   * @default true
   * @platform ios, android, web
   */
  enableCodeBlockWrapToggle?: boolean;
  /**
   * Translations for screen reader announcements. On web only the
   * `codeBlock` group applies. It labels the line wrap toggle. The other
   * groups are ignored.
   * @platform ios, android, web
   */
  accessibilityLabels?: AccessibilityLabels;
  /**
   * Controls whether tapping a task list checkbox toggles its checked state.
   *
   * When `true` (default), tapping the checkbox toggles it and fires
   * `onTaskListItemPress`. When `false`, the checkbox renders its markdown
   * state read-only: the tap is fully inert — no visual toggle and no
   * `onTaskListItemPress` emission. Text selection and links in the same row
   * are unaffected.
   *
   * On web the checkbox keeps its normal appearance and is marked
   * `readOnly` / `aria-disabled` rather than `disabled`, so it stays visually
   * consistent with iOS and Android. It is also made pointer-inert
   * (`pointer-events: none`) so the browser cannot paint hover or active
   * states on a checkbox that cannot be toggled.
   *
   * @default true
   * @platform ios, android, web
   */
  enableTaskListItemToggle?: boolean;
  /**
   * Controls text selection.
   * - iOS: Controls text selection and link previews on long press.
   * - Android: Controls text selection.
   * - Web: Applies `user-select: none` when `false`.
   * @default true
   * @platform ios, android, web
   */
  selectable?: boolean;
  /**
   * Color of the text selection highlight.
   * @platform web
   */
  selectionColor?: string;
  /**
   * Controls how spoiler text is displayed before being revealed.
   * - `'particles'` (default): animated particle overlay.
   * - `'solid'`: opaque rectangle covering the text.
   * @default 'particles'
   * @platform ios, android, web
   */
  spoilerOverlay?: 'particles' | 'solid';
  /**
   * When false (default), removes trailing margin from the last element to
   * eliminate bottom spacing.
   * When true, keeps the trailing margin from the last element's marginBottom style.
   * @default false
   * @platform ios, android, web
   */
  allowTrailingMargin?: boolean;
  /**
   * Text direction. By default (or `'auto'`) each paragraph, heading, list,
   * blockquote and table cell resolves its own direction from its first
   * strong character, so mixed Arabic/English documents lay out per paragraph.
   * `'ltr'` / `'rtl'` force one direction for the whole document.
   * @platform web
   */
  dir?: 'ltr' | 'rtl' | 'auto';
  /**
   * Admonition header titles by type. Omitted types keep the English title;
   * an empty string shows the icon only.
   * @platform ios, android, macos, web
   */
  admonitionTitles?: AdmonitionTitles;
  /**
   * React replacements for blocks, keyed by kind: a paragraph whose only
   * content is an image or a link, `<video>` blocks and code blocks, directly
   * in the document, a blockquote or an admonition, outside any list. Return
   * nothing (`undefined`) to keep the default rendering for a block.
   * @platform ios, android, web
   */
  renderers?: MarkdownRenderers;
  /**
   * Chooses the `src` used for each image instead of its Markdown URL. Headers
   * are ignored on web, where `<img>` requests cannot carry them. Until it
   * answers, and when a promise rejects or resolves to an empty `uri`, the
   * image renders without a source.
   * @platform ios, android, web
   */
  resolveImageSource?: (
    image: MarkdownImageOccurrence
  ) =>
    | MarkdownImageSource
    | undefined
    | Promise<MarkdownImageSource | undefined>;
  /**
   * Called with the document's links whenever they change, and once with the
   * first ones: every inline link, autolink and bare URL in document order.
   * Links that `linkRecognition` adds are not reported.
   * @platform ios, android, web
   */
  onLinksChange?: (links: MarkdownLinkOccurrence[]) => void;
}
