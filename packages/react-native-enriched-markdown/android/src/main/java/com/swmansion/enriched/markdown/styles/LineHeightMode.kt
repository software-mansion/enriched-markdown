package com.swmansion.enriched.markdown.styles

/**
 * A block style's `lineHeightMode`. [MINIMUM] lets a line grow to fit a taller run; [EXACT] holds
 * every line at `lineHeight`, as React Native Text does.
 */
enum class LineHeightMode {
  MINIMUM,
  EXACT,
  ;

  companion object {
    fun fromString(value: String): LineHeightMode = if (value == "exact") EXACT else MINIMUM
  }
}
