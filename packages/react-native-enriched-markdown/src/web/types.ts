import type { ComponentType, ReactNode } from 'react';
import type { MarkdownStyleInternal } from '../types/MarkdownStyleInternal';
import type { Styles } from './styles';
import type {
  LinkPressEvent,
  LinkLongPressEvent,
  ImagePressEvent,
  TaskListItemPressEvent,
  CodeBlockPressEvent,
  LatexErrorEvent,
  CopyPressEvent,
} from '../types/events';
import type { KaTeXInstance } from './katex';
import type { ResolvedAdmonitionTitles } from '../admonitionDefaults';
import type { LinkPillContent } from '../types/linkPill';
import type { CodeBlockWrap } from './codeBlockWrap';

export type NodeType =
  | 'Document'
  | 'Paragraph'
  | 'Text'
  | 'Link'
  | 'Heading'
  | 'LineBreak'
  | 'SoftBreak'
  | 'Strong'
  | 'Emphasis'
  | 'Strikethrough'
  | 'Underline'
  | 'Spoiler'
  | 'Superscript'
  | 'Subscript'
  | 'Highlight'
  | 'Code'
  | 'Image'
  | 'Blockquote'
  | 'UnorderedList'
  | 'OrderedList'
  | 'ListItem'
  | 'CodeBlock'
  | 'ThematicBreak'
  | 'Table'
  | 'TableHead'
  | 'TableBody'
  | 'TableRow'
  | 'TableHeaderCell'
  | 'TableCell'
  | 'LatexMathInline'
  | 'LatexMathDisplay'
  | 'BlankLine'
  | 'Admonition'
  | 'Video';

export interface NodeAttributes {
  level?: string;
  url?: string;
  /** Stamped by recognizeTextLinks() — not present in the raw WASM output. */
  recognizedLink?: string;
  title?: string;
  language?: string;
  fenceChar?: string;
  start?: string;
  isTask?: string;
  taskChecked?: string;
  /** Stamped by indexTaskItems() — not present in the raw WASM output. */
  taskIndex?: number;
  /** Stamped by markInlineImages() — not present in the raw WASM output. */
  isInline?: boolean;
  colCount?: string;
  headRowCount?: string;
  bodyRowCount?: string;
  /** "note"/"tip"/"important"/"warning"/"caution" for a MD_BLOCK_ADMONITION. */
  admonitionType?: string;
  align?: 'left' | 'center' | 'right' | 'default';
  /** Present on BlankLine nodes — count of blank lines in the source run. */
  count?: string;
  /** Stamped by collectBlocks() on the paragraph, video or code block a `renderers` entry may replace. */
  blockSlotId?: string;
  /** Stamped by collectBlocks() on every Image; the key for `resolveImageSource`. */
  imageOccurrenceId?: string;
}

export interface ASTNode {
  type: NodeType;
  /** Present on Text, Code, LatexMathInline, LatexMathDisplay nodes. */
  content?: string;
  /** Present on nodes that carry structural metadata (Heading, Link, etc.). */
  attributes?: NodeAttributes;
  /** Child nodes; absent on leaf nodes (Text, LineBreak, SoftBreak, ThematicBreak). */
  children?: ASTNode[];
}

export interface RendererCallbacks {
  onLinkPress?: (event: LinkPressEvent) => void;
  onLinkLongPress?: (event: LinkLongPressEvent) => void;
  onImagePress?: (event: ImagePressEvent) => void;
  onTaskListItemPress?: (event: TaskListItemPressEvent) => void;
  onCodeBlockPress?: (event: CodeBlockPressEvent) => void;
  onLatexError?: (event: LatexErrorEvent) => void;
  onCopyPress?: (event: CopyPressEvent) => void;
}

export interface RenderCapabilities {
  katex: KaTeXInstance | null;
  /** When false, task list checkboxes render read-only and ignore clicks. */
  enableTaskListItemToggle: boolean;
  /** React replacements by block id (`renderers` results that were not null). */
  blockSlots?: ReadonlyMap<string, ReactNode>;
  /**
   * Resolved `src` by image occurrence id. `null` means pending, rejected or
   * empty: render the image without a source. Absent ids load the Markdown URL.
   */
  imageSources?: ReadonlyMap<string, string | null>;
  /**
   * `dir` for each top-level block. `'auto'` resolves every paragraph from its
   * first strong character, like native; `undefined` inherits a forced root `dir`.
   */
  blockDir: 'auto' | undefined;
  admonitionTitles?: ResolvedAdmonitionTitles;
  /** `linkPillContent` prop: per-link pill label and icon, keyed by exact URL. */
  linkPillContent?: Readonly<Record<string, LinkPillContent>>;
  /** `linkRel` prop: extra `rel` tokens appended to `noopener noreferrer`. */
  linkRel?: string | ((url: string) => string | undefined);
  spoilerOverlay: 'particles' | 'solid';
  openCodeBlock?: ASTNode;
  codeBlockWrap?: CodeBlockWrap;
}

export interface RendererProps {
  node: ASTNode;
  style: MarkdownStyleInternal;
  styles: Styles;
  parentType?: NodeType;
  /** Position among the parent node's children. */
  index?: number;
  callbacks: RendererCallbacks;
  capabilities: RenderCapabilities;
  renderChildren: (node: ASTNode) => ReactNode;
}

export type RendererMap = Partial<
  Record<NodeType, ComponentType<RendererProps>>
>;
