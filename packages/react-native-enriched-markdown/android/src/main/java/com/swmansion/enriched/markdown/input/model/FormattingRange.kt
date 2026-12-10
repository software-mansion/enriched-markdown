package com.swmansion.enriched.markdown.input.model

internal const val IMAGE_PLACEHOLDER = '\uFFFC'

/**
 * Deliberately NOT a data class: [start]/[end] mutate as edits shift ranges, so
 * value-based equals/hashCode would silently break set/map lookups. Identity
 * semantics are the safe default for a mutable model.
 */
class FormattingRange(
  val type: StyleType,
  override var start: Int,
  override var end: Int,
  var url: String? = null,
  val alt: String? = null,
) : MutableRangeBounds {
  val length: Int get() = end - start

  fun withBounds(
    start: Int,
    end: Int,
  ): FormattingRange = FormattingRange(type, start, end, url, alt)
}
