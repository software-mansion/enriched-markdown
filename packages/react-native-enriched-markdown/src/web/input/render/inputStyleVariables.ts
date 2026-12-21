import type {
  HeadingStyle,
  MarkdownTextInputStyle,
} from '../../../types/MarkdownTextInputStyle';
import {
  ADMONITION_TYPES,
  type AdmonitionType,
  type ResolvedAdmonitionTitles,
} from '../../../admonitionDefaults';
import { DEFAULT_NORMALIZED_STYLE } from '../../../normalizeMarkdownStyle.web';
import { publicKey, type SyntaxToken } from '../../../syntaxColorDefaults';
import { SYNTAX_TOKEN_KEYS } from '../../codeHighlight';
import { HEADING_BLOCK_TYPES } from '../model/blocks';

type HeadingLevelKey = (typeof HEADING_BLOCK_TYPES)[number];

// `markdownStyle` reaches the stylesheet as custom properties on the editor
// element, so each instance is themed without a stylesheet of its own. Every
// rule that reads one falls back to the default it had before.
export const inputStyleVar = {
  strongColor: '--enrm-strong-color',
  emColor: '--enrm-em-color',
  linkColor: '--enrm-link-color',
  linkBackground: '--enrm-link-bg',
  linkDecoration: '--enrm-link-decoration',
  linkStruckDecoration: '--enrm-link-struck-decoration',
  spoilerColor: '--enrm-spoiler-color',
  spoilerBackground: '--enrm-spoiler-bg',
  listItemSpacing: '--enrm-list-item-spacing',
  blockquoteBorderColor: '--enrm-blockquote-border-color',
  blockquoteBorderWidth: '--enrm-blockquote-border-width',
  blockquoteGapWidth: '--enrm-blockquote-gap-width',
  blockquoteColor: '--enrm-blockquote-color',
  admonitionColor: (type: AdmonitionType) => `--enrm-admonition-${type}-color`,
  admonitionBackground: (type: AdmonitionType) =>
    `--enrm-admonition-${type}-bg`,
  admonitionTitle: (type: AdmonitionType) => `--enrm-admonition-${type}-title`,
  codeBlockColor: '--enrm-code-block-color',
  codeBlockBackground: '--enrm-code-block-bg',
  codeBlockBorderColor: '--enrm-code-block-border-color',
  codeBlockBorderWidth: '--enrm-code-block-border-width',
  codeBlockBorderRadius: '--enrm-code-block-border-radius',
  codeBlockPadding: '--enrm-code-block-padding',
  codeBlockFontFamily: '--enrm-code-block-font-family',
  codeBlockFontSize: '--enrm-code-block-font-size',
  codeBlockSyntaxColor: (token: SyntaxToken) =>
    `--enrm-code-block-syntax-${publicKey(token)}`,
  inlineImageSize: '--enrm-inline-image-size',
  taskListCheckedColor: '--enrm-task-checked-color',
  taskListBorderColor: '--enrm-task-border-color',
  taskListCheckmarkColor: '--enrm-task-checkmark-color',
  taskListCheckboxSize: '--enrm-task-checkbox-size',
  taskListCheckboxBorderRadius: '--enrm-task-checkbox-border-radius',
  taskListCheckedTextColor: '--enrm-task-checked-text-color',
  taskListCheckedDecoration: '--enrm-task-checked-decoration',
  tableBorderColor: '--enrm-table-border-color',
  tableBorderWidth: '--enrm-table-border-width',
  tableHeaderBackground: '--enrm-table-header-bg',
  tableHeaderColor: '--enrm-table-header-color',
  tableCellPaddingHorizontal: '--enrm-table-cell-padding-x',
  tableCellPaddingVertical: '--enrm-table-cell-padding-y',
  headingFontSize: (level: HeadingLevelKey) => `--enrm-${level}-font-size`,
  headingLineHeight: (level: HeadingLevelKey) => `--enrm-${level}-line-height`,
  headingFontWeight: (level: HeadingLevelKey) => `--enrm-${level}-font-weight`,
  headingColor: (level: HeadingLevelKey) => `--enrm-${level}-color`,
} as const;

function codeBlockVariables(
  codeBlock: MarkdownTextInputStyle['codeBlock'],
  out: Record<string, string>
): void {
  if (codeBlock === undefined) {
    return;
  }
  if (codeBlock.color !== undefined) {
    out[inputStyleVar.codeBlockColor] = codeBlock.color;
  }
  if (codeBlock.backgroundColor !== undefined) {
    out[inputStyleVar.codeBlockBackground] = codeBlock.backgroundColor;
  }
  if (codeBlock.borderColor !== undefined) {
    out[inputStyleVar.codeBlockBorderColor] = codeBlock.borderColor;
  }
  if (codeBlock.borderWidth !== undefined) {
    out[inputStyleVar.codeBlockBorderWidth] = `${codeBlock.borderWidth}px`;
  }
  if (codeBlock.borderRadius !== undefined) {
    out[inputStyleVar.codeBlockBorderRadius] = `${codeBlock.borderRadius}px`;
  }
  if (codeBlock.padding !== undefined) {
    out[inputStyleVar.codeBlockPadding] = `${codeBlock.padding}px`;
  }
  if (codeBlock.fontFamily !== undefined) {
    out[inputStyleVar.codeBlockFontFamily] = codeBlock.fontFamily;
  }
  if (codeBlock.fontSize !== undefined) {
    out[inputStyleVar.codeBlockFontSize] = `${codeBlock.fontSize}px`;
  }
  for (const token of SYNTAX_TOKEN_KEYS) {
    const color = codeBlock.syntaxColors?.[publicKey(token)];
    if (color !== undefined) {
      out[inputStyleVar.codeBlockSyntaxColor(token)] = color;
    }
  }
}

function admonitionVariables(
  admonitions: NonNullable<MarkdownTextInputStyle['blockquote']>['admonitions'],
  out: Record<string, string>
): void {
  for (const type of ADMONITION_TYPES) {
    const colors = admonitions?.[type];
    if (colors?.color) {
      out[inputStyleVar.admonitionColor(type)] = colors.color;
    }
    if (colors?.backgroundColor) {
      out[inputStyleVar.admonitionBackground(type)] = colors.backgroundColor;
    }
  }
}

export function cssString(text: string): string {
  let escaped = '';
  for (const char of text) {
    const code = char.charCodeAt(0);
    if (char === '"' || char === '\\') {
      escaped += `\\${char}`;
    } else if (code < 0x20 || code === 0x7f) {
      escaped += `\\${code.toString(16)} `;
    } else {
      escaped += char;
    }
  }
  return `"${escaped}"`;
}

// The titles reach the stylesheet as strings: a header is generated content.
export function admonitionTitleVariables(
  titles: ResolvedAdmonitionTitles
): Record<string, string> {
  const out: Record<string, string> = {};
  for (const type of ADMONITION_TYPES) {
    out[inputStyleVar.admonitionTitle(type)] = cssString(titles[type]);
  }
  return out;
}

function taskListVariables(
  taskList: MarkdownTextInputStyle['taskList'],
  out: Record<string, string>
): void {
  if (taskList === undefined) {
    return;
  }
  if (taskList.checkedColor !== undefined) {
    out[inputStyleVar.taskListCheckedColor] = taskList.checkedColor;
  }
  if (taskList.borderColor !== undefined) {
    out[inputStyleVar.taskListBorderColor] = taskList.borderColor;
  }
  if (taskList.checkmarkColor !== undefined) {
    out[inputStyleVar.taskListCheckmarkColor] = taskList.checkmarkColor;
  }
  if (taskList.checkboxSize !== undefined) {
    out[inputStyleVar.taskListCheckboxSize] = `${taskList.checkboxSize}px`;
  }
  if (taskList.checkboxBorderRadius !== undefined) {
    out[inputStyleVar.taskListCheckboxBorderRadius] =
      `${taskList.checkboxBorderRadius}px`;
  }
  if (taskList.checkedTextColor !== undefined) {
    out[inputStyleVar.taskListCheckedTextColor] = taskList.checkedTextColor;
  }
  if (taskList.checkedStrikethrough === true) {
    out[inputStyleVar.taskListCheckedDecoration] = 'line-through';
  }
}

function tableVariables(
  table: MarkdownTextInputStyle['table'],
  out: Record<string, string>
): void {
  if (table === undefined) {
    return;
  }
  if (table.borderColor !== undefined) {
    out[inputStyleVar.tableBorderColor] = table.borderColor;
  }
  if (table.borderWidth !== undefined) {
    out[inputStyleVar.tableBorderWidth] = `${table.borderWidth}px`;
  }
  if (table.headerBackgroundColor !== undefined) {
    out[inputStyleVar.tableHeaderBackground] = table.headerBackgroundColor;
  }
  if (table.headerTextColor !== undefined) {
    out[inputStyleVar.tableHeaderColor] = table.headerTextColor;
  }
  if (table.cellPaddingHorizontal !== undefined) {
    out[inputStyleVar.tableCellPaddingHorizontal] =
      `${table.cellPaddingHorizontal}px`;
  }
  if (table.cellPaddingVertical !== undefined) {
    out[inputStyleVar.tableCellPaddingVertical] =
      `${table.cellPaddingVertical}px`;
  }
}

function headingVariables(
  level: HeadingLevelKey,
  heading: HeadingStyle | undefined,
  out: Record<string, string>
): void {
  if (heading === undefined) {
    return;
  }
  if (heading.fontSize !== undefined) {
    // The line height keeps the default's proportion, so a bigger heading
    // does not overlap the line above it.
    const { fontSize, lineHeight } = DEFAULT_NORMALIZED_STYLE[level];
    out[inputStyleVar.headingFontSize(level)] = `${heading.fontSize}px`;
    out[inputStyleVar.headingLineHeight(level)] =
      `${Math.round((heading.fontSize * lineHeight) / fontSize)}px`;
  }
  if (heading.fontWeight !== undefined) {
    out[inputStyleVar.headingFontWeight(level)] = heading.fontWeight;
  }
  if (heading.color !== undefined) {
    out[inputStyleVar.headingColor(level)] = heading.color;
  }
}

// `linkVariants` is not mapped: it styles links by url pattern, which a
// per-element custom property cannot express.
export function inputStyleVariables(
  style: MarkdownTextInputStyle | undefined
): Record<string, string> {
  const out: Record<string, string> = {};
  if (style === undefined) {
    return out;
  }
  if (style.strong?.color !== undefined) {
    out[inputStyleVar.strongColor] = style.strong.color;
  }
  if (style.em?.color !== undefined) {
    out[inputStyleVar.emColor] = style.em.color;
  }
  if (style.link?.color !== undefined) {
    out[inputStyleVar.linkColor] = style.link.color;
  }
  if (style.link?.backgroundColor !== undefined) {
    out[inputStyleVar.linkBackground] = style.link.backgroundColor;
  }
  if (style.link?.underline === false) {
    out[inputStyleVar.linkDecoration] = 'none';
    out[inputStyleVar.linkStruckDecoration] = 'line-through';
  }
  if (style.spoiler?.color !== undefined) {
    out[inputStyleVar.spoilerColor] = style.spoiler.color;
  }
  if (style.spoiler?.backgroundColor !== undefined) {
    out[inputStyleVar.spoilerBackground] = style.spoiler.backgroundColor;
  }
  if (style.list?.itemSpacing !== undefined) {
    out[inputStyleVar.listItemSpacing] = `${style.list.itemSpacing}px`;
  }
  if (style.blockquote?.borderColor !== undefined) {
    out[inputStyleVar.blockquoteBorderColor] = style.blockquote.borderColor;
  }
  if (style.blockquote?.borderWidth !== undefined) {
    out[inputStyleVar.blockquoteBorderWidth] =
      `${style.blockquote.borderWidth}px`;
  }
  if (style.blockquote?.gapWidth !== undefined) {
    out[inputStyleVar.blockquoteGapWidth] = `${style.blockquote.gapWidth}px`;
  }
  if (style.blockquote?.color !== undefined) {
    out[inputStyleVar.blockquoteColor] = style.blockquote.color;
  }
  admonitionVariables(style.blockquote?.admonitions, out);
  if (style.inlineImage?.size !== undefined) {
    out[inputStyleVar.inlineImageSize] = `${style.inlineImage.size}px`;
  }
  codeBlockVariables(style.codeBlock, out);
  taskListVariables(style.taskList, out);
  tableVariables(style.table, out);
  for (const level of HEADING_BLOCK_TYPES) {
    headingVariables(level, style[level], out);
  }
  return out;
}
