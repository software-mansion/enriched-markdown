package com.swmansion.enriched.markdown.input.model

import android.graphics.Typeface

data class InputFormatterStyle(
  val boldColor: Int?,
  val italicColor: Int?,
  val linkColor: Int,
  val linkUnderline: Boolean,
  val linkBackgroundColor: Int,
  val linkVariants: List<InputLinkVariantStyle>,
  val spoilerColor: Int,
  val spoilerBackgroundColor: Int,
  /** Per-level heading styling, indexed 0..5 for H1..H6. Always length 6. */
  val headings: List<InputHeadingStyle>,
  /**
   * Extra vertical spacing (dp) above each list item, from `markdownStyle.list.itemSpacing`.
   * Kept in dp (not px) so this stays a pure style value; the list block handlers convert
   * to px with the display density they hold.
   */
  val listItemSpacing: Float = 0f,
  /** `markdownStyle.blockquote`: bar color, bar and gap widths in dp, text color. */
  val blockquoteBorderColor: Int = 0,
  val blockquoteBorderWidth: Float = 0f,
  val blockquoteGapWidth: Float = 0f,
  val blockquoteColor: Int? = null,
  val admonitions: List<InputAdmonitionStyle> = emptyList(),
  val admonitionTitles: List<String> = emptyList(),
  val codeBlockColor: Int? = null,
  val codeBlockBackgroundColor: Int = 0,
  val codeBlockBorderColor: Int = 0,
  val codeBlockBorderWidth: Float = 0f,
  val codeBlockBorderRadius: Float = 0f,
  val codeBlockPadding: Float = 0f,
  val codeBlockTypeface: Typeface? = null,
  val codeBlockFontSizePx: Float? = null,
  /** Indexed by `HighlightTokenType`. */
  val codeBlockSyntaxColors: List<Int> = emptyList(),
  val taskListCheckedColor: Int = 0,
  val taskListBorderColor: Int = 0,
  val taskListCheckmarkColor: Int = 0,
  val taskListCheckboxSize: Float = 0f,
  val taskListCheckboxBorderRadius: Float = 0f,
  val taskListCheckedTextColor: Int? = null,
  val taskListCheckedStrikethrough: Boolean = false,
  val tableBorderColor: Int = 0,
  val tableBorderWidth: Float = 0f,
  val tableHeaderBackgroundColor: Int = 0,
  val tableHeaderTextColor: Int? = null,
  val tableCellPaddingHorizontal: Float = 0f,
  val tableCellPaddingVertical: Float = 0f,
  val inlineImageSize: Float = 20f,
) {
  /**
   * Resolves the heading style for an H-level (1-6), clamping out-of-range levels
   * to the nearest valid level so a malformed parse can never crash the formatter.
   */
  fun headingStyle(level: Int): InputHeadingStyle = headings[(level - 1).coerceIn(0, headings.size - 1)]

  fun admonitionStyle(kind: AdmonitionKind): InputAdmonitionStyle =
    admonitions.getOrNull(kind.ordinal) ?: InputAdmonitionStyle(blockquoteBorderColor, 0)

  fun admonitionTitle(kind: AdmonitionKind): String = admonitionTitles.getOrNull(kind.ordinal).orEmpty()
}

data class InputAdmonitionStyle(
  val color: Int,
  val backgroundColor: Int,
)

/**
 * Resolved per-level heading style for the input editor.
 *
 * @property fontSizePx font size in pixels (already converted from the SP prop),
 *   or null to leave the base text size unchanged.
 * @property fontWeight parsed font weight (e.g. [android.graphics.Typeface.BOLD]),
 *   or [com.facebook.react.common.ReactConstants.UNSET] when unspecified.
 * @property color text color, or null to keep the editor's default color.
 */
data class InputHeadingStyle(
  val fontSizePx: Float?,
  val fontWeight: Int,
  val color: Int?,
)

data class InputLinkVariantStyle(
  val pattern: String,
  val color: Int,
  val underline: Boolean,
  val backgroundColor: Int,
) {
  val compiledRegex: Regex? =
    try {
      Regex(pattern)
    } catch (_: Exception) {
      null
    }
}
