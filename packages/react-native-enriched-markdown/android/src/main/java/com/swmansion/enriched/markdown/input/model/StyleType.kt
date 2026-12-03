package com.swmansion.enriched.markdown.input.model

enum class StyleType {
  BOLD,
  ITALIC,
  UNDERLINE,
  STRIKETHROUGH,
  LINK,
  SPOILER,
  IMAGE,
  ;

  companion object {
    val TEXT_STYLES: List<StyleType> = entries.filter { it != IMAGE }
  }
}
