import { Platform, processColor, type ColorValue } from 'react-native';
import type {
  HeadingStyle,
  LinkStyle,
  MarkdownTextInputStyle,
} from './types/MarkdownTextInputStyle';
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
  DEFAULT_TASK_LIST_CHECKED_COLOR_ANDROID,
  DEFAULT_TASK_LIST_CHECKMARK_COLOR,
} from './inputStyleDefaults';
import {
  resolveAdmonitionColors,
  type ResolvedAdmonitions,
} from './admonitionDefaults';
import { normalizeLinkVariantEntries } from './linkVariantUtils';
import { normalizeColor } from './normalizeColor';
import { resolveSyntaxColors, type SyntaxToken } from './syntaxColorDefaults';
import {
  DEFAULT_HEADING_FONT_WEIGHT,
  HEADING_DEFAULTS,
  type HeadingLevelKey,
} from './headingDefaults';

interface LinkVariantEntryInternal {
  pattern: string;
  color: ColorValue;
  underline: boolean;
  backgroundColor: ColorValue;
}

interface HeadingStyleInternal {
  fontSize: number;
  fontWeight: string;
  color: ColorValue;
}

interface MarkdownTextInputStyleInternal {
  strong: {
    color?: ColorValue;
  };
  em: {
    color?: ColorValue;
  };
  link: {
    color: ColorValue;
    underline: boolean;
    backgroundColor: ColorValue;
  };
  linkVariants: LinkVariantEntryInternal[];
  spoiler: {
    color: ColorValue;
    backgroundColor: ColorValue;
  };
  h1: HeadingStyleInternal;
  h2: HeadingStyleInternal;
  h3: HeadingStyleInternal;
  h4: HeadingStyleInternal;
  h5: HeadingStyleInternal;
  h6: HeadingStyleInternal;
  list: {
    itemSpacing: number;
  };
  blockquote: {
    borderColor: ColorValue;
    borderWidth: number;
    gapWidth: number;
    color: ColorValue;
    admonitions: ResolvedAdmonitions<ColorValue>;
  };
  inlineImage: {
    size: number;
  };
  codeBlock: {
    color: ColorValue;
    backgroundColor: ColorValue;
    borderColor: ColorValue;
    borderWidth: number;
    borderRadius: number;
    padding: number;
    fontFamily: string;
    fontSize: number;
    syntaxColors: Record<SyntaxToken, ColorValue>;
  };
  taskList: {
    checkedColor: ColorValue;
    borderColor: ColorValue;
    checkmarkColor: ColorValue;
    checkboxSize: number;
    checkboxBorderRadius: number;
    checkedTextColor?: ColorValue;
    checkedStrikethrough: boolean;
  };
  table: {
    borderColor: ColorValue;
    borderWidth: number;
    headerBackgroundColor: ColorValue;
    headerTextColor?: ColorValue;
    cellPaddingHorizontal: number;
    cellPaddingVertical: number;
  };
}

// Defaults shared with the read-only renderer via headingDefaults; consumers
// override per level via markdownStyle h1..h6.
const defaultHeadingInternal = (key: HeadingLevelKey): HeadingStyleInternal => {
  const d = HEADING_DEFAULTS[key];
  return {
    fontSize: d.fontSize,
    fontWeight: DEFAULT_HEADING_FONT_WEIGHT,
    color: processColor(d.color)!,
  };
};

const defaultInternal: MarkdownTextInputStyleInternal = Object.freeze({
  strong: {
    color: undefined,
  },
  em: {
    color: undefined,
  },
  link: {
    color: processColor(DEFAULT_LINK_COLOR)!,
    underline: true,
    backgroundColor: processColor(DEFAULT_LINK_BG_COLOR)!,
  },
  linkVariants: [],
  spoiler: {
    color: processColor(DEFAULT_SPOILER_COLOR)!,
    backgroundColor: processColor(DEFAULT_SPOILER_BG_COLOR)!,
  },
  h1: defaultHeadingInternal('h1'),
  h2: defaultHeadingInternal('h2'),
  h3: defaultHeadingInternal('h3'),
  h4: defaultHeadingInternal('h4'),
  h5: defaultHeadingInternal('h5'),
  h6: defaultHeadingInternal('h6'),
  list: {
    itemSpacing: 0,
  },
  blockquote: {
    borderColor: processColor(DEFAULT_BLOCKQUOTE_BORDER_COLOR)!,
    borderWidth: DEFAULT_BLOCKQUOTE_BORDER_WIDTH,
    gapWidth: DEFAULT_BLOCKQUOTE_GAP_WIDTH,
    color: processColor(DEFAULT_BLOCKQUOTE_COLOR)!,
    admonitions: resolveAdmonitionColors(undefined, normalizeColor),
  },
  inlineImage: {
    size: DEFAULT_INLINE_IMAGE_SIZE,
  },
  codeBlock: {
    color: processColor(DEFAULT_CODE_BLOCK_COLOR)!,
    backgroundColor: processColor(DEFAULT_CODE_BLOCK_BG_COLOR)!,
    borderColor: processColor(DEFAULT_CODE_BLOCK_BORDER_COLOR)!,
    borderWidth: DEFAULT_CODE_BLOCK_BORDER_WIDTH,
    borderRadius: DEFAULT_CODE_BLOCK_BORDER_RADIUS,
    padding: DEFAULT_CODE_BLOCK_PADDING,
    fontFamily: Platform.select({ ios: 'Menlo', default: 'monospace' })!,
    fontSize: DEFAULT_CODE_BLOCK_FONT_SIZE,
    syntaxColors: resolveSyntaxColors(
      undefined,
      processColor(DEFAULT_CODE_BLOCK_COLOR)!,
      normalizeColor
    ),
  },
  taskList: {
    checkedColor: processColor(
      Platform.OS === 'android'
        ? DEFAULT_TASK_LIST_CHECKED_COLOR_ANDROID
        : DEFAULT_TASK_LIST_CHECKED_COLOR
    )!,
    borderColor: processColor(DEFAULT_TASK_LIST_BORDER_COLOR)!,
    checkmarkColor: processColor(DEFAULT_TASK_LIST_CHECKMARK_COLOR)!,
    checkboxSize: 0,
    checkboxBorderRadius: DEFAULT_TASK_LIST_CHECKBOX_BORDER_RADIUS,
    checkedTextColor: undefined,
    checkedStrikethrough: false,
  },
  table: {
    borderColor: processColor(DEFAULT_TABLE_BORDER_COLOR)!,
    borderWidth: DEFAULT_TABLE_BORDER_WIDTH,
    headerBackgroundColor: processColor(DEFAULT_TABLE_HEADER_BG_COLOR)!,
    headerTextColor: undefined,
    cellPaddingHorizontal: DEFAULT_TABLE_CELL_PADDING_HORIZONTAL,
    cellPaddingVertical: DEFAULT_TABLE_CELL_PADDING_VERTICAL,
  },
});

const normalizeHeadingStyle = (
  key: HeadingLevelKey,
  style: HeadingStyle | undefined
): HeadingStyleInternal => {
  const fallback = defaultInternal[key];
  return {
    fontSize: style?.fontSize ?? fallback.fontSize,
    fontWeight: style?.fontWeight ?? fallback.fontWeight,
    color: normalizeColor(style?.color) ?? fallback.color,
  };
};

let cachedInput: MarkdownTextInputStyle | undefined;
let cachedResult: MarkdownTextInputStyleInternal | undefined;

function normalizeInputLinkStyle(
  style: LinkStyle | undefined,
  fallback: MarkdownTextInputStyleInternal['link']
): MarkdownTextInputStyleInternal['link'] {
  return {
    color: normalizeColor(style?.color) ?? fallback.color,
    underline: style?.underline ?? fallback.underline,
    backgroundColor:
      normalizeColor(style?.backgroundColor) ?? fallback.backgroundColor,
  };
}

export const normalizeMarkdownTextInputStyle = (
  style?: MarkdownTextInputStyle
): MarkdownTextInputStyleInternal => {
  if (!style || Object.keys(style).length === 0) {
    return defaultInternal;
  }

  if (style === cachedInput && cachedResult) {
    return cachedResult;
  }

  const linkBase = normalizeInputLinkStyle(style.link, defaultInternal.link);
  const codeBlockColor =
    normalizeColor(style.codeBlock?.color) ?? defaultInternal.codeBlock.color;
  const result: MarkdownTextInputStyleInternal = {
    strong: {
      color: normalizeColor(style.strong?.color),
    },
    em: {
      color: normalizeColor(style.em?.color),
    },
    link: linkBase,
    linkVariants: normalizeLinkVariantEntries(style.linkVariants).map(
      ([pattern, override]) => ({
        pattern,
        color: normalizeColor(override.color) ?? linkBase.color,
        underline: override.underline ?? linkBase.underline,
        backgroundColor:
          normalizeColor(override.backgroundColor) ??
          defaultInternal.link.backgroundColor,
      })
    ),
    spoiler: {
      color:
        normalizeColor(style.spoiler?.color) ?? defaultInternal.spoiler.color,
      backgroundColor:
        normalizeColor(style.spoiler?.backgroundColor) ??
        defaultInternal.spoiler.backgroundColor,
    },
    h1: normalizeHeadingStyle('h1', style.h1),
    h2: normalizeHeadingStyle('h2', style.h2),
    h3: normalizeHeadingStyle('h3', style.h3),
    h4: normalizeHeadingStyle('h4', style.h4),
    h5: normalizeHeadingStyle('h5', style.h5),
    h6: normalizeHeadingStyle('h6', style.h6),
    list: {
      itemSpacing: style.list?.itemSpacing ?? defaultInternal.list.itemSpacing,
    },
    blockquote: {
      borderColor:
        normalizeColor(style.blockquote?.borderColor) ??
        defaultInternal.blockquote.borderColor,
      borderWidth:
        style.blockquote?.borderWidth ?? defaultInternal.blockquote.borderWidth,
      gapWidth:
        style.blockquote?.gapWidth ?? defaultInternal.blockquote.gapWidth,
      color:
        normalizeColor(style.blockquote?.color) ??
        defaultInternal.blockquote.color,
      admonitions: resolveAdmonitionColors(
        style.blockquote?.admonitions,
        normalizeColor
      ),
    },
    inlineImage: {
      size: style.inlineImage?.size ?? defaultInternal.inlineImage.size,
    },
    codeBlock: {
      color: codeBlockColor,
      backgroundColor:
        normalizeColor(style.codeBlock?.backgroundColor) ??
        defaultInternal.codeBlock.backgroundColor,
      borderColor:
        normalizeColor(style.codeBlock?.borderColor) ??
        defaultInternal.codeBlock.borderColor,
      borderWidth:
        style.codeBlock?.borderWidth ?? defaultInternal.codeBlock.borderWidth,
      borderRadius:
        style.codeBlock?.borderRadius ?? defaultInternal.codeBlock.borderRadius,
      padding: style.codeBlock?.padding ?? defaultInternal.codeBlock.padding,
      fontFamily:
        style.codeBlock?.fontFamily ?? defaultInternal.codeBlock.fontFamily,
      fontSize: style.codeBlock?.fontSize ?? defaultInternal.codeBlock.fontSize,
      syntaxColors: resolveSyntaxColors(
        style.codeBlock?.syntaxColors,
        codeBlockColor,
        normalizeColor
      ),
    },
    taskList: {
      checkedColor:
        normalizeColor(style.taskList?.checkedColor) ??
        defaultInternal.taskList.checkedColor,
      borderColor:
        normalizeColor(style.taskList?.borderColor) ??
        defaultInternal.taskList.borderColor,
      checkmarkColor:
        normalizeColor(style.taskList?.checkmarkColor) ??
        defaultInternal.taskList.checkmarkColor,
      checkboxSize:
        style.taskList?.checkboxSize ?? defaultInternal.taskList.checkboxSize,
      checkboxBorderRadius:
        style.taskList?.checkboxBorderRadius ??
        defaultInternal.taskList.checkboxBorderRadius,
      checkedTextColor: normalizeColor(style.taskList?.checkedTextColor),
      checkedStrikethrough:
        style.taskList?.checkedStrikethrough ??
        defaultInternal.taskList.checkedStrikethrough,
    },
    table: {
      borderColor:
        normalizeColor(style.table?.borderColor) ??
        defaultInternal.table.borderColor,
      borderWidth:
        style.table?.borderWidth ?? defaultInternal.table.borderWidth,
      headerBackgroundColor:
        normalizeColor(style.table?.headerBackgroundColor) ??
        defaultInternal.table.headerBackgroundColor,
      headerTextColor: normalizeColor(style.table?.headerTextColor),
      cellPaddingHorizontal:
        style.table?.cellPaddingHorizontal ??
        defaultInternal.table.cellPaddingHorizontal,
      cellPaddingVertical:
        style.table?.cellPaddingVertical ??
        defaultInternal.table.cellPaddingVertical,
    },
  };

  cachedInput = style;
  cachedResult = result;
  return result;
};
