export { EnrichedMarkdownText, default } from './web/EnrichedMarkdownText';
export { EnrichedMarkdownTextInput } from './EnrichedMarkdownTextInput.web';
export { createMarkdownStream } from './markdownStream';
export { registerKaTeX } from './web/katex';
export type { KaTeXInstance } from './web/katex';
export { configureCodeHighlight } from './web/codeHighlight';
export type { CodeHighlightConfig } from './web/codeHighlight';
export type { MarkdownStream } from './markdownStream';
export type {
  CaretRect,
  EnrichedMarkdownTextInputInstance,
  EnrichedMarkdownTextInputProps,
  StyleState,
  HistoryState,
  HeadingLevel,
  MeasureCallback,
  MeasureInWindowCallback,
  MeasureLayoutCallback,
} from './EnrichedMarkdownTextInput.web';
export type { EnrichedMarkdownTextProps } from './types/MarkdownTextProps.web';
export type {
  MarkdownBlockPlacement,
  MarkdownSlotBlock,
  MarkdownMediaBlock,
  MarkdownImageBlock,
  MarkdownVideoBlock,
  MarkdownLinkBlock,
  MarkdownCodeBlock,
  MarkdownBlock,
  MarkdownRenderers,
  MarkdownImagePlacement,
  MarkdownImageOccurrence,
  MarkdownImageSource,
  MarkdownLinkOccurrence,
} from './types/markdownBlocks';
export type { Md4cFlags } from './types/MarkdownStyle';
export type { MarkdownStyle } from './types/WebMarkdownStyle';
export type {
  AdmonitionTitles,
  AdmonitionType,
} from './types/admonitionTitles';
export { DEFAULT_ADMONITION_TITLES } from './admonitionDefaults';
export {
  DEFAULT_ACCESSIBILITY_LABELS,
  resolveAccessibilityLabels,
} from './accessibilityLabelDefaults';

// Every name the native entry exports, so imports in code shared across
// platforms (and in React Native projects whose TypeScript resolves this entry)
// resolve against either; `__tests__/shared-public-types.test.ts` enforces it.
// All of these are free of `react-native`. The component prop types still
// differ: the web ones leave out native-only props.
export type {
  AccessibilityLabels,
  ResolvedAccessibilityLabels,
} from './types/AccessibilityLabels';
export type {
  LinkVariantStyle,
  LinkPillStyle,
  LinkInlineIconStyle,
  ParagraphStyle,
  HeadingStyle as TextHeadingStyle,
  AdmonitionColors,
  AdmonitionsStyle,
  BlockquoteStyle,
  ListStyle,
  CodeBlockSyntaxColors,
  CodeBlockStyle,
  LinkStyle,
  StrongStyle,
  EmphasisStyle,
  StrikethroughStyle,
  UnderlineStyle,
  CodeStyle,
  ImageStyle as MarkdownImageStyle,
  VideoStyle,
  InlineImageStyle,
  ThematicBreakStyle,
  TableStyle,
  TaskListStyle,
  MathStyle,
  InlineMathStyle,
  SpoilerParticlesStyle,
  SpoilerSolidStyle,
  SpoilerStyle,
  SuperscriptStyle,
  SubscriptStyle,
  HighlightStyle,
} from './types/MarkdownStyle';
export type { LinkPillContent } from './types/linkPill';
export type { LinkRecognition } from './types/linkRecognition';
export type { TextPressEvent } from './types/events';
export type { HeadingStyle } from './types/MarkdownTextInputStyle';
export type {
  LinkContextMenuItem,
  ContextMenuItem as TextContextMenuItem,
  SelectionMenuConfig as TextSelectionMenuConfig,
  SelectionMenuPluralLabels as TextSelectionMenuPluralLabels,
  StreamingConfig,
  StreamingAnimation,
  StreamingFade,
  StreamingGradient,
} from './types/sharedTextProps';
export type {
  ContextMenuItem,
  InputSelectionMenuConfig,
  FormatMenuConfig,
  MarkdownShortcutsConfig,
  OnKeyPressEvent,
  OnLinkDetected,
  OnStartMentionEvent,
  OnChangeMentionEvent,
  OnEndMentionEvent,
} from './types/sharedInputTypes';
export type { MarkdownTextInputStyle } from './types/MarkdownTextInputStyle';
export type {
  LinkPressEvent,
  LinkLongPressEvent,
  ImagePressEvent,
  TaskListItemPressEvent,
  CopyPressEvent,
  LatexErrorEvent,
  CodeBlockPressEvent,
  SelectionCopyEvent,
} from './types/events';
