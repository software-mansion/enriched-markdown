import { DEFAULT_NORMALIZED_STYLE } from '../../../normalizeMarkdownStyle.web';
import {
  DEFAULT_BLOCKQUOTE_BORDER_COLOR,
  DEFAULT_BLOCKQUOTE_BORDER_WIDTH,
  DEFAULT_BLOCKQUOTE_COLOR,
  DEFAULT_BLOCKQUOTE_GAP_WIDTH,
  DEFAULT_CODE_BLOCK_BG_COLOR,
  DEFAULT_CODE_BLOCK_BORDER_COLOR,
  DEFAULT_CODE_BLOCK_BORDER_RADIUS,
  DEFAULT_CODE_BLOCK_BORDER_WIDTH,
  DEFAULT_CODE_BLOCK_COLOR,
  DEFAULT_CODE_BLOCK_FONT_SIZE,
  DEFAULT_CODE_BLOCK_PADDING,
  DEFAULT_INLINE_IMAGE_SIZE,
  DEFAULT_LINK_BG_COLOR,
  DEFAULT_LINK_COLOR,
  DEFAULT_SPOILER_BG_COLOR,
  DEFAULT_SPOILER_COLOR,
  DEFAULT_TABLE_BORDER_COLOR,
  DEFAULT_TABLE_BORDER_WIDTH,
  DEFAULT_TABLE_CELL_PADDING_HORIZONTAL,
  DEFAULT_TABLE_CELL_PADDING_VERTICAL,
  DEFAULT_TABLE_HEADER_BG_COLOR,
  DEFAULT_TASK_LIST_BORDER_COLOR,
  DEFAULT_TASK_LIST_CHECKBOX_BORDER_RADIUS,
  DEFAULT_TASK_LIST_CHECKED_COLOR,
  DEFAULT_TASK_LIST_CHECKMARK_COLOR,
  TASK_LIST_CHECKBOX_FONT_SIZE_RATIO,
} from '../../../inputStyleDefaults';
import { SYNTAX_COLOR_DEFAULTS } from '../../../syntaxColorDefaults';
import { SYNTAX_TOKEN_KEYS } from '../../codeHighlight';
import { injectStyleOnce } from '../../injectStyle';
import { CHECKBOX_BORDER_RATIO, checkmarkPolygon } from '../../taskCheckmark';
import {
  HEADING_BLOCK_TYPES,
  LIST_INDENT_PER_DEPTH,
  MAX_LIST_DEPTH,
} from '../model/blocks';
import { codeTokenHighlight } from './CodeTokenPainter';
import {
  TABLE_CELL_CLASS,
  TABLE_CELL_FILLER_CLASS,
  TABLE_CELL_SEPARATOR_CLASS,
  TIGHT_TABLES_ATTRIBUTE,
} from './DomRenderer';
import { inputStyleVar } from './inputStyleVariables';

export const ENRM_INPUT_CLASS = 'enrm-input';
// Set with `data-selection-color` by the `selectionColor` prop. Only then
// does the `::selection` rule apply: an unset variable there would replace
// the browser's own highlight with none.
export const ENRM_INPUT_SELECTION_VAR = '--enrm-input-selection-bg';

const defaults = DEFAULT_NORMALIZED_STYLE;

function headingRules(): string {
  return HEADING_BLOCK_TYPES.map((level) => {
    const { fontSize, lineHeight, color, fontWeight } = defaults[level];
    return `.${ENRM_INPUT_CLASS} [data-block="${level}"] { font-size: var(${inputStyleVar.headingFontSize(level)}, ${fontSize}px); line-height: var(${inputStyleVar.headingLineHeight(level)}, ${lineHeight}px); color: var(${inputStyleVar.headingColor(level)}, ${color}); font-weight: var(${inputStyleVar.headingFontWeight(level)}, ${fontWeight}); }`;
  }).join('\n');
}

// Dot, then ring, then square for everything deeper - the cap the native
// drawers use and what a browser's own `ul` markers do.
function bulletShape(depth: number): string {
  switch (Math.min(depth, 2)) {
    case 0:
      return 'background: currentColor; border-radius: 50%;';
    case 1:
      return 'border: 1px solid currentColor; border-radius: 50%;';
    default:
      return 'background: currentColor;';
  }
}

const IMAGE_SIZE = `var(${inputStyleVar.inlineImageSize}, ${DEFAULT_INLINE_IMAGE_SIZE}px)`;

const CODE_LINE = `.${ENRM_INPUT_CLASS} > [data-block="code-block"]`;
const CODE_COLOR = `var(${inputStyleVar.codeBlockColor}, ${DEFAULT_CODE_BLOCK_COLOR})`;
const CODE_BORDER_WIDTH = `var(${inputStyleVar.codeBlockBorderWidth}, ${DEFAULT_CODE_BLOCK_BORDER_WIDTH}px)`;
const CODE_BORDER_RADIUS = `var(${inputStyleVar.codeBlockBorderRadius}, ${DEFAULT_CODE_BLOCK_BORDER_RADIUS}px)`;
const CODE_PADDING = `var(${inputStyleVar.codeBlockPadding}, ${DEFAULT_CODE_BLOCK_PADDING}px)`;

function syntaxRules(): string {
  return SYNTAX_TOKEN_KEYS.map(
    (token) =>
      `${CODE_LINE} ::highlight(${codeTokenHighlight(token)}) { color: var(${inputStyleVar.codeBlockSyntaxColor(token)}, ${SYNTAX_COLOR_DEFAULTS[token] ?? CODE_COLOR}); }`
  ).join('\n');
}

// Space between a number or a checkbox and the item's text.
const MARKER_GAP = 4;
// Keeps the default checkbox (0.9em of 16px) within the bullets' indent.
const MIN_CHECKBOX_GAP = 3;

const TASK_LINE = `.${ENRM_INPUT_CLASS} [data-block="task-list-item"]`;
const CHECKBOX_SIZE = `var(${inputStyleVar.taskListCheckboxSize}, ${TASK_LIST_CHECKBOX_FONT_SIZE_RATIO}em)`;
const CHECKBOX_BORDER_WIDTH = `max(1px, ${CHECKBOX_SIZE} * ${CHECKBOX_BORDER_RATIO})`;
const CHECKBOX_TOP = `calc(0.5lh - ${CHECKBOX_SIZE} / 2)`;

const TABLE_ROW = `.${ENRM_INPUT_CLASS} > [data-block="table-row"]`;
const TABLE_CELL = `${TABLE_ROW} > .${TABLE_CELL_CLASS}, ${TABLE_ROW} > .${TABLE_CELL_FILLER_CLASS}`;
const HEADER_ROW = `${TABLE_ROW}:first-child, .${ENRM_INPUT_CLASS} > :not([data-block="table-row"]) + [data-block="table-row"]`;
// An empty column still has room for a caret and a few characters.
const TABLE_CELL_MIN_WIDTH = 48;

function listRules(): string {
  const rules: string[] = [];
  for (let depth = 0; depth <= MAX_LIST_DEPTH; depth++) {
    const indent = (depth + 1) * LIST_INDENT_PER_DEPTH;
    const markerLeft = depth * LIST_INDENT_PER_DEPTH;
    const markerEnd = `100% - ${indent - MARKER_GAP}px`;
    const checkboxStart = `${markerLeft}px + max(0px, ${LIST_INDENT_PER_DEPTH - MARKER_GAP}px - ${CHECKBOX_SIZE})`;
    rules.push(
      `.${ENRM_INPUT_CLASS} [data-depth="${depth}"] { padding-inline-start: ${indent}px; }`,
      `.${ENRM_INPUT_CLASS} [data-block="unordered-list-item"][data-depth="${depth}"]::before { inset-inline-start: ${markerLeft + 4}px; ${bulletShape(depth)} }`,
      // The number grows away from the text from a fixed end, as on native,
      // so "10." and up do not run into the text.
      `.${ENRM_INPUT_CLASS} [data-block="ordered-list-item"][data-depth="${depth}"]::before { inset-inline-end: calc(${markerEnd}); }`,
      `${TASK_LINE}[data-depth="${depth}"] { padding-inline-start: calc(${markerLeft}px + max(${LIST_INDENT_PER_DEPTH}px, ${CHECKBOX_SIZE} + ${MIN_CHECKBOX_GAP}px)); }`,
      `${TASK_LINE}[data-depth="${depth}"]::before { inset-inline-start: calc(${checkboxStart}); }`,
      `${TASK_LINE}[data-depth="${depth}"]::after { inset-inline-start: calc(${checkboxStart} + ${CHECKBOX_BORDER_WIDTH}); }`
    );
  }
  return rules.join('\n');
}

const INPUT_CSS = `
.${ENRM_INPUT_CLASS} {
  white-space: pre-wrap;
  position: relative;
  overflow-wrap: break-word;
}
/* Typography at zero specificity, so a consumer's className overrides it:
   the stylesheet is injected after the app's, and a same-specificity rule
   here would otherwise win. */
:where(.${ENRM_INPUT_CLASS}) {
  font-family: ${defaults.paragraph.fontFamily};
  font-size: ${defaults.paragraph.fontSize}px;
  line-height: ${defaults.paragraph.lineHeight}px;
  color: ${defaults.paragraph.color};
}
.${ENRM_INPUT_CLASS}[data-empty]::before {
  content: attr(data-placeholder);
  position: absolute;
  top: 0;
  inset-inline-start: 0;
  padding: inherit;
  color: var(--enrm-placeholder-color, #9ca3af);
  pointer-events: none;
  white-space: pre-wrap;
}
/* Every line, not only those with a block: a list or heading marker is
   positioned against its line, and switching thousands of laid-out lines
   from static to relative at once (select-all into a list, or its undo)
   costs Blink seconds of layout - 2.5 s for 20k lines, against 0.14 s when
   only the block attributes change. */
.${ENRM_INPUT_CLASS} > * {
  position: relative;
}
/* A margin, not padding: the markers are positioned inside the line's box. */
.${ENRM_INPUT_CLASS} [data-block$="list-item"] {
  margin-top: var(${inputStyleVar.listItemSpacing}, 0px);
}
.${ENRM_INPUT_CLASS} [data-block="unordered-list-item"]::before {
  content: '';
  position: absolute;
  top: ${defaults.list.lineHeight / 2 - 3}px;
  width: 6px;
  height: 6px;
  color: ${defaults.list.markerColor};
}
.${ENRM_INPUT_CLASS} [data-block="ordered-list-item"]::before {
  content: attr(data-ordinal) '.';
  position: absolute;
  text-align: end;
  white-space: nowrap;
  color: ${defaults.list.markerColor};
  font-weight: ${defaults.list.markerFontWeight};
}
${TASK_LINE}::before {
  content: '';
  position: absolute;
  box-sizing: border-box;
  top: ${CHECKBOX_TOP};
  width: ${CHECKBOX_SIZE};
  height: ${CHECKBOX_SIZE};
  border: ${CHECKBOX_BORDER_WIDTH} solid var(${inputStyleVar.taskListBorderColor}, ${DEFAULT_TASK_LIST_BORDER_COLOR});
  border-radius: var(${inputStyleVar.taskListCheckboxBorderRadius}, ${DEFAULT_TASK_LIST_CHECKBOX_BORDER_RADIUS}px);
}
${TASK_LINE}[data-checked]::before {
  border-color: transparent;
  background: var(${inputStyleVar.taskListCheckedColor}, ${DEFAULT_TASK_LIST_CHECKED_COLOR});
}
${TASK_LINE}[data-checked]::after {
  content: '';
  position: absolute;
  top: calc(${CHECKBOX_TOP} + ${CHECKBOX_BORDER_WIDTH});
  width: calc(${CHECKBOX_SIZE} - 2 * ${CHECKBOX_BORDER_WIDTH});
  height: calc(${CHECKBOX_SIZE} - 2 * ${CHECKBOX_BORDER_WIDTH});
  background: var(${inputStyleVar.taskListCheckmarkColor}, ${DEFAULT_TASK_LIST_CHECKMARK_COLOR});
  clip-path: ${checkmarkPolygon(defaults.taskList.checkboxSize)};
}
${TASK_LINE}[data-checked] {
  color: var(${inputStyleVar.taskListCheckedTextColor});
  text-decoration: var(${inputStyleVar.taskListCheckedDecoration}, none);
}
@media (forced-colors: active) {
  ${TASK_LINE}[data-checked]::before { forced-color-adjust: none; background: CanvasText; }
  ${TASK_LINE}[data-checked]::after { forced-color-adjust: none; background: Canvas; }
}
.${ENRM_INPUT_CLASS} [data-block="blockquote"] {
  padding-inline-start: calc(var(${inputStyleVar.blockquoteBorderWidth}, ${DEFAULT_BLOCKQUOTE_BORDER_WIDTH}px) + var(${inputStyleVar.blockquoteGapWidth}, ${DEFAULT_BLOCKQUOTE_GAP_WIDTH}px));
  color: var(${inputStyleVar.blockquoteColor}, ${DEFAULT_BLOCKQUOTE_COLOR});
}
.${ENRM_INPUT_CLASS} [data-block="blockquote"]::before {
  content: '';
  position: absolute;
  top: 0;
  bottom: 0;
  inset-inline-start: 0;
  width: var(${inputStyleVar.blockquoteBorderWidth}, ${DEFAULT_BLOCKQUOTE_BORDER_WIDTH}px);
  background: var(${inputStyleVar.blockquoteBorderColor}, ${DEFAULT_BLOCKQUOTE_BORDER_COLOR});
}
${CODE_LINE} {
  font-family: var(${inputStyleVar.codeBlockFontFamily}, ${defaults.codeBlock.fontFamily});
  font-size: var(${inputStyleVar.codeBlockFontSize}, ${DEFAULT_CODE_BLOCK_FONT_SIZE}px);
  line-height: max(1lh, 1.5em);
  color: ${CODE_COLOR};
  background: var(${inputStyleVar.codeBlockBackground}, ${DEFAULT_CODE_BLOCK_BG_COLOR});
  border: 0 solid var(${inputStyleVar.codeBlockBorderColor}, ${DEFAULT_CODE_BLOCK_BORDER_COLOR});
  border-inline-width: ${CODE_BORDER_WIDTH};
  padding-inline: ${CODE_PADDING};
}
${CODE_LINE}:first-child, .${ENRM_INPUT_CLASS} > :not([data-block="code-block"]) + [data-block="code-block"] {
  border-top-width: ${CODE_BORDER_WIDTH};
  border-start-start-radius: ${CODE_BORDER_RADIUS};
  border-start-end-radius: ${CODE_BORDER_RADIUS};
  padding-top: ${CODE_PADDING};
}
${CODE_LINE}:not(:has(+ [data-block="code-block"])) {
  border-bottom-width: ${CODE_BORDER_WIDTH};
  border-end-start-radius: ${CODE_BORDER_RADIUS};
  border-end-end-radius: ${CODE_BORDER_RADIUS};
  padding-bottom: ${CODE_PADDING};
}
${syntaxRules()}
/* Adjacent row lines lay out as one table: the browser wraps them in an
   anonymous table box, which takes its border model from the input. */
.${ENRM_INPUT_CLASS} {
  border-collapse: collapse;
}
${TABLE_ROW} {
  display: table-row;
}
${TABLE_CELL} {
  display: table-cell;
  box-sizing: border-box;
  min-width: ${TABLE_CELL_MIN_WIDTH}px;
  vertical-align: top;
  border: var(${inputStyleVar.tableBorderWidth}, ${DEFAULT_TABLE_BORDER_WIDTH}px) solid var(${inputStyleVar.tableBorderColor}, ${DEFAULT_TABLE_BORDER_COLOR});
  padding: var(${inputStyleVar.tableCellPaddingVertical}, ${DEFAULT_TABLE_CELL_PADDING_VERTICAL}px) var(${inputStyleVar.tableCellPaddingHorizontal}, ${DEFAULT_TABLE_CELL_PADDING_HORIZONTAL}px);
}
${TABLE_ROW} > [data-long-word] {
  overflow-wrap: anywhere;
}
.${ENRM_INPUT_CLASS}[${TIGHT_TABLES_ATTRIBUTE}] > [data-block="table-row"] > * {
  min-width: 0;
  overflow-wrap: anywhere;
}
${TABLE_ROW} > .${TABLE_CELL_SEPARATOR_CLASS} {
  display: none;
}
${TABLE_ROW} > [data-align="l"] { text-align: left; }
${TABLE_ROW} > [data-align="c"] { text-align: center; }
${TABLE_ROW} > [data-align="r"] { text-align: right; }
:is(${HEADER_ROW}) > * {
  font-weight: bold;
  color: var(${inputStyleVar.tableHeaderColor});
  background: var(${inputStyleVar.tableHeaderBackground}, ${DEFAULT_TABLE_HEADER_BG_COLOR});
}
${headingRules()}
${listRules()}
.${ENRM_INPUT_CLASS}[data-selection-color] ::selection {
  background-color: var(${ENRM_INPUT_SELECTION_VAR});
}
/* With the variable unset, color is invalid at computed-value time and
   inherits, so bold and italic keep the surrounding color by default. */
.${ENRM_INPUT_CLASS} .enrm-strong { font-weight: bold; color: var(${inputStyleVar.strongColor}); }
.${ENRM_INPUT_CLASS} .enrm-em { font-style: italic; color: var(${inputStyleVar.emColor}); }
.${ENRM_INPUT_CLASS} .enrm-underline { text-decoration: underline; }
.${ENRM_INPUT_CLASS} .enrm-strikethrough { color: ${defaults.strikethrough.color}; text-decoration: line-through; }
.${ENRM_INPUT_CLASS} .enrm-underline.enrm-strikethrough { text-decoration: underline line-through; }
.${ENRM_INPUT_CLASS} .enrm-link { color: var(${inputStyleVar.linkColor}, ${DEFAULT_LINK_COLOR}); background-color: var(${inputStyleVar.linkBackground}, ${DEFAULT_LINK_BG_COLOR}); text-decoration: var(${inputStyleVar.linkDecoration}, underline); }
.${ENRM_INPUT_CLASS} .enrm-link.enrm-strikethrough { text-decoration: var(${inputStyleVar.linkStruckDecoration}, underline line-through); }
.${ENRM_INPUT_CLASS} .enrm-spoiler { color: var(${inputStyleVar.spoilerColor}, ${DEFAULT_SPOILER_COLOR}); background: var(${inputStyleVar.spoilerBackground}, ${DEFAULT_SPOILER_BG_COLOR}); border-radius: 4px; }
.${ENRM_INPUT_CLASS} .enrm-image { display: inline; width: ${IMAGE_SIZE}; height: ${IMAGE_SIZE}; object-fit: contain; vertical-align: middle; }
@supports (vertical-align: 1cap) {
  .${ENRM_INPUT_CLASS} .enrm-image { vertical-align: calc(0.5cap - ${IMAGE_SIZE} / 2); }
}
`;

export function injectInputStyles(): void {
  injectStyleOnce('enrm-input-style', INPUT_CSS);
}
