package com.swmansion.enriched.markdown.input.model

enum class StyleType(
  val inheritsTypedText: Boolean = true,
) {
  BOLD,
  ITALIC,
  UNDERLINE,
  STRIKETHROUGH,
  LINK(inheritsTypedText = false),
  SPOILER,
  IMAGE(inheritsTypedText = false),
  ;

  companion object {
    val TEXT_STYLES: List<StyleType> = entries.filter { it != IMAGE }
  }
}
