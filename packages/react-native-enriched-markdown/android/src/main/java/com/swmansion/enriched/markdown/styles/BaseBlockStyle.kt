package com.swmansion.enriched.markdown.styles

interface BaseBlockStyle {
  val fontSize: Float
  val fontFamily: String
  val fontWeight: String
  val color: Int
  val marginTop: Float
  val marginBottom: Float
  val lineHeight: Float

  /** Extra space between characters in pixels, scaled like [fontSize]. */
  val letterSpacing: Float get() = 0f
  val lineHeightMode: LineHeightMode get() = LineHeightMode.MINIMUM
}
