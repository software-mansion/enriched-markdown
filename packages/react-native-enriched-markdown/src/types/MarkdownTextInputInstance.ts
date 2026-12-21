import type { AdmonitionType } from './admonitionTitles';

export type HeadingLevel = 1 | 2 | 3 | 4 | 5 | 6;

export type TableColumnAlignment = 'left' | 'center' | 'right' | 'none';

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
  /**
   * `type` is the type of the admonition at the start of the selection.
   * Outside an admonition it is `'note'`.
   */
  admonition: { isActive: boolean; type: AdmonitionType };
  /**
   * `language` is the word after the opening fence of the code block at the
   * start of the selection. It is `""` when there is none.
   */
  codeBlock: { isActive: boolean; language: string };
  /** `checked` is the state of the task item at the start of the selection. */
  taskList: { isActive: boolean; depth: number; checked: boolean };
  /**
   * The table cell at the start of the selection. `row` and `column` count
   * from 0 and row 0 is the header. Outside a table they are 0 and
   * `alignment` is `'none'`.
   */
  table: {
    isActive: boolean;
    row: number;
    column: number;
    alignment: TableColumnAlignment;
  };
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
  /**
   * Turns the selected lines into an admonition of this type. On an
   * admonition of the same type it turns them back into plain lines.
   */
  toggleAdmonition: (type: AdmonitionType) => void;
  toggleCodeBlock: () => void;
  /**
   * Sets the language of every code block the selection touches, e.g. `'ts'`.
   * An empty string removes it. Does nothing outside a code block.
   */
  setCodeBlockLanguage: (language: string) => void;
  toggleTaskList: () => void;
  toggleTaskListItemChecked: () => void;
  indentList: () => void;
  outdentList: () => void;
  setLink: (url: string) => void;
  insertLink: (text: string, url: string) => void;
  insertText: (text: string) => void;
  insertImage: (url: string, alt?: string) => void;
  /**
   * Inserts an empty table. The first row is the header, so `rows` counts it.
   * Does nothing when the selection is already in a table. @default 2 by 2
   */
  insertTable: (rows?: number, columns?: number) => void;
  /** Adds an empty row below the one with the caret. */
  insertTableRow: () => void;
  /** Adds an empty column to the right of the one with the caret. */
  insertTableColumn: () => void;
  /** Removes the row with the caret. Removing the only row removes the table. */
  removeTableRow: () => void;
  /** Removes the column with the caret. Removing the only column removes the table. */
  removeTableColumn: () => void;
  /** Aligns the column with the caret. */
  setTableColumnAlignment: (alignment: TableColumnAlignment) => void;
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
