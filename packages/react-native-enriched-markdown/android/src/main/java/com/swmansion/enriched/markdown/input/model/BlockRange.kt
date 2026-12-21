package com.swmansion.enriched.markdown.input.model

/**
 * A block-level element occupying a paragraph/line range. Mirrors [FormattingRange]
 * but for block scope: the range always covers whole lines.
 *
 * Deliberately NOT a data class: [start]/[end] mutate as edits shift ranges, so
 * value-based equals/hashCode would silently break set/map lookups. Identity
 * semantics are the safe default for a mutable model.
 *
 * @property type the block kind (PARAGRAPH is the implicit default).
 * @property start inclusive start offset, in plain-text characters.
 * @property end exclusive end offset, in plain-text characters.
 * @property level generic integer payload, 0 by default. Headings use it for the
 *   H-level (1-6); list items use it for nesting depth; admonitions use it for the kind.
 * @property ordinal 1-based position of an ordered list item among its adjacent
 *   siblings at the same depth, or of a table row in its table; recomputed by the
 *   store's metadata passes.
 * @property language the word after a code block's opening fence, empty when there is none.
 * @property checked whether a task list item is ticked.
 * @property alignments one character per column of a table row's table: l, c, r or -.
 */
class BlockRange(
  val type: BlockType,
  override var start: Int,
  override var end: Int,
  var level: Int = 0,
  var ordinal: Int = 1,
  var language: String = "",
  var checked: Boolean = false,
  var alignments: String = "",
) : MutableRangeBounds {
  val length: Int get() = end - start

  fun copy(): BlockRange = withBounds(start, end)

  fun withBounds(
    start: Int,
    end: Int,
  ): BlockRange = BlockRange(type, start, end, level, ordinal, language, checked, alignments)
}
