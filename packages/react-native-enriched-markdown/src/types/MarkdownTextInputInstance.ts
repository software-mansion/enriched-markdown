export type HeadingLevel = 1 | 2 | 3 | 4 | 5 | 6;

export interface StyleState {
  bold: { isActive: boolean };
  italic: { isActive: boolean };
  underline: { isActive: boolean };
  strikethrough: { isActive: boolean };
  spoiler: { isActive: boolean };
  /**
   * The link at the selection: the one containing the first selected
   * character, or, for a collapsed caret, the one the caret is inside or right
   * after. `setLink` and `removeLink` act on this same link. `destination` is
   * `""` when there is no link, and can also be `""` for a link with an empty
   * URL.
   */
  link: { isActive: boolean; destination: string };
  heading: { isActive: boolean; level: HeadingLevel };
  unorderedList: { isActive: boolean; depth: number };
  orderedList: { isActive: boolean; depth: number };
  blockquote: { isActive: boolean };
  codeBlock: { isActive: boolean };
  /** `checked` is the state of the task item at the start of the selection. */
  taskList: { isActive: boolean; depth: number; checked: boolean };
}

/**
 * Whether `undo()` and `redo()` have a step to take. Reported through
 * `onChangeHistoryState`, which is web-only for now.
 */
export interface HistoryState {
  canUndo: boolean;
  canRedo: boolean;
}

export interface CaretRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

export type MeasureCallback = (
  x: number,
  y: number,
  width: number,
  height: number,
  pageX: number,
  pageY: number
) => void;

export type MeasureInWindowCallback = (
  x: number,
  y: number,
  width: number,
  height: number
) => void;

export type MeasureLayoutCallback = (
  left: number,
  top: number,
  width: number,
  height: number
) => void;

export interface MarkdownTextInputInstance<Node = unknown> {
  focus: () => void;
  blur: () => void;
  measure: (callback: MeasureCallback) => void;
  measureInWindow: (callback: MeasureInWindowCallback) => void;
  measureLayout: (
    relativeTo: number | Node,
    onSuccess: MeasureLayoutCallback,
    onFail?: () => void
  ) => void;
  setValue: (markdown: string) => void;
  setSelection: (start: number, end: number) => void;
  toggleBold: () => void;
  toggleItalic: () => void;
  toggleUnderline: () => void;
  toggleStrikethrough: () => void;
  toggleSpoiler: () => void;
  toggleHeading: (level: HeadingLevel) => void;
  toggleUnorderedList: () => void;
  toggleOrderedList: () => void;
  toggleBlockquote: () => void;
  toggleCodeBlock: () => void;
  toggleTaskList: () => void;
  toggleTaskListItemChecked: () => void;
  indentList: () => void;
  outdentList: () => void;
  setLink: (url: string) => void;
  insertLink: (text: string, url: string) => void;
  insertText: (text: string) => void;
  insertImage: (url: string, alt?: string) => void;
  insertHorizontalRule: () => void;
  insertMention: (displayText: string, url: string) => void;
  startMention: (indicator: string) => void;
  removeLink: () => void;
  copyToClipboard: () => void;
  /** Web-only for now: a no-op on iOS and Android. */
  undo: () => void;
  /** Web-only for now: a no-op on iOS and Android. */
  redo: () => void;
  getMarkdown: () => Promise<string>;
  getCaretRect: () => Promise<CaretRect>;
}
