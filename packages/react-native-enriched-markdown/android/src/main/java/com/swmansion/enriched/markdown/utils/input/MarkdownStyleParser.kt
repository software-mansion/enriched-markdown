package com.swmansion.enriched.markdown.utils.input

import android.content.res.AssetManager
import com.facebook.react.bridge.ReadableMap
import com.facebook.react.common.ReactConstants
import com.facebook.react.uimanager.PixelUtil
import com.facebook.react.views.text.ReactTypefaceUtils
import com.swmansion.enriched.markdown.input.model.InputFormatterStyle
import com.swmansion.enriched.markdown.input.model.InputHeadingStyle
import com.swmansion.enriched.markdown.input.model.InputLinkVariantStyle
import com.swmansion.enriched.markdown.utils.common.getBooleanOrDefault
import com.swmansion.enriched.markdown.utils.common.getFloatOrDefault
import com.swmansion.enriched.markdown.utils.common.getIntOrDefault
import com.swmansion.enriched.markdown.utils.common.getStringOrDefault

object MarkdownStyleParser {
  private const val DEFAULT_INLINE_IMAGE_SIZE = 20f
  private const val DEFAULT_THEMATIC_BREAK_COLOR = 0xFFD1D5DB.toInt()
  private const val DEFAULT_THEMATIC_BREAK_HEIGHT = 1f
  private const val DEFAULT_THEMATIC_BREAK_MARGIN = 8f

  fun parse(
    map: ReadableMap,
    assets: AssetManager,
  ): InputFormatterStyle {
    val strongMap = map.getMap("strong")
    val emMap = map.getMap("em")
    val linkMap = map.getMap("link")
    val spoilerMap = map.getMap("spoiler")
    val listMap = map.getMap("list")
    val blockquoteMap = map.getMap("blockquote")
    val codeBlockMap = map.getMap("codeBlock")
    val taskListMap = map.getMap("taskList")
    val thematicBreakMap = map.getMap("thematicBreak")

    return InputFormatterStyle(
      boldColor = if (strongMap?.hasKey("color") == true) strongMap.getInt("color") else null,
      italicColor = if (emMap?.hasKey("color") == true) emMap.getInt("color") else null,
      linkColor = linkMap!!.getInt("color"),
      linkUnderline = linkMap.getBoolean("underline"),
      linkBackgroundColor = linkMap.getInt("backgroundColor"),
      linkVariants = parseLinkVariants(map),
      spoilerColor = spoilerMap!!.getInt("color"),
      spoilerBackgroundColor = spoilerMap.getInt("backgroundColor"),
      headings = parseHeadings(map),
      listItemSpacing =
        if (listMap?.hasKey("itemSpacing") == true) listMap.getDouble("itemSpacing").toFloat() else 0f,
      blockquoteBorderColor = blockquoteMap.getIntOrDefault("borderColor", 0),
      blockquoteBorderWidth = blockquoteMap.getFloatOrDefault("borderWidth", 0f),
      blockquoteGapWidth = blockquoteMap.getFloatOrDefault("gapWidth", 0f),
      blockquoteColor = if (blockquoteMap?.hasKey("color") == true) blockquoteMap.getInt("color") else null,
      codeBlockColor = if (codeBlockMap?.hasKey("color") == true) codeBlockMap.getInt("color") else null,
      codeBlockBackgroundColor = codeBlockMap.getIntOrDefault("backgroundColor", 0),
      codeBlockBorderColor = codeBlockMap.getIntOrDefault("borderColor", 0),
      codeBlockBorderWidth = codeBlockMap.getFloatOrDefault("borderWidth", 0f),
      codeBlockBorderRadius = codeBlockMap.getFloatOrDefault("borderRadius", 0f),
      codeBlockPadding = codeBlockMap.getFloatOrDefault("padding", 0f),
      codeBlockTypeface =
        codeBlockMap.getStringOrDefault("fontFamily", "").takeIf { it.isNotEmpty() }?.let { fontFamily ->
          ReactTypefaceUtils.applyStyles(null, ReactConstants.UNSET, ReactConstants.UNSET, fontFamily, assets)
        },
      codeBlockFontSizePx =
        if (codeBlockMap?.hasKey("fontSize") == true) PixelUtil.toPixelFromSP(codeBlockMap.getDouble("fontSize")) else null,
      taskListCheckedColor = taskListMap.getIntOrDefault("checkedColor", 0),
      taskListBorderColor = taskListMap.getIntOrDefault("borderColor", 0),
      taskListCheckmarkColor = taskListMap.getIntOrDefault("checkmarkColor", 0),
      taskListCheckboxSize = taskListMap.getFloatOrDefault("checkboxSize", 0f),
      taskListCheckboxBorderRadius = taskListMap.getFloatOrDefault("checkboxBorderRadius", 0f),
      taskListCheckedTextColor =
        if (taskListMap?.hasKey("checkedTextColor") == true) taskListMap.getInt("checkedTextColor") else null,
      taskListCheckedStrikethrough = taskListMap.getBooleanOrDefault("checkedStrikethrough", false),
      inlineImageSize = map.getMap("inlineImage").getFloatOrDefault("size", DEFAULT_INLINE_IMAGE_SIZE),
      thematicBreakColor = thematicBreakMap.getIntOrDefault("color", DEFAULT_THEMATIC_BREAK_COLOR),
      thematicBreakHeight = thematicBreakMap.getFloatOrDefault("height", DEFAULT_THEMATIC_BREAK_HEIGHT),
      thematicBreakMarginTop = thematicBreakMap.getFloatOrDefault("marginTop", DEFAULT_THEMATIC_BREAK_MARGIN),
      thematicBreakMarginBottom = thematicBreakMap.getFloatOrDefault("marginBottom", DEFAULT_THEMATIC_BREAK_MARGIN),
    )
  }

  // Mirrors the readonly renderer's h1..h6 markdownStyle. fontSize arrives in SP
  // (matching the JS prop) and is converted to px so the input span can size text
  // identically to the read view.
  private fun parseHeadings(map: ReadableMap): List<InputHeadingStyle> =
    (1..6).map { level ->
      val headingMap = map.getMap("h$level")
      InputHeadingStyle(
        fontSizePx =
          if (headingMap?.hasKey("fontSize") == true) {
            PixelUtil.toPixelFromSP(headingMap.getDouble("fontSize"))
          } else {
            null
          },
        fontWeight =
          if (headingMap?.hasKey("fontWeight") == true) {
            ReactTypefaceUtils.parseFontWeight(headingMap.getString("fontWeight"))
          } else {
            ReactConstants.UNSET
          },
        color = if (headingMap?.hasKey("color") == true) headingMap.getInt("color") else null,
      )
    }

  private fun parseLinkVariants(map: ReadableMap): List<InputLinkVariantStyle> {
    if (!map.hasKey("linkVariants")) return emptyList()
    val variants = map.getArray("linkVariants") ?: return emptyList()
    return (0 until variants.size()).mapNotNull { index ->
      val variant = variants.getMap(index) ?: return@mapNotNull null
      InputLinkVariantStyle(
        pattern = variant.getString("pattern") ?: return@mapNotNull null,
        color = variant.getInt("color"),
        underline = variant.getBoolean("underline"),
        backgroundColor = variant.getInt("backgroundColor"),
      )
    }
  }
}
