package com.swmansion.enriched.markdown.input.formatting

import com.swmansion.enriched.markdown.input.model.BlockRange
import com.swmansion.enriched.markdown.input.model.BlockType

/** The code lines of [blockRanges] grouped into blocks: adjacent lines share one. */
internal fun codeBlocks(blockRanges: List<BlockRange>): List<List<BlockRange>> {
  val blocks = mutableListOf<MutableList<BlockRange>>()
  for (line in blockRanges) {
    if (line.type != BlockType.CODE_BLOCK) continue
    val current = blocks.lastOrNull()
    if (current != null && current.last().end + 1 == line.start) current.add(line) else blocks.add(mutableListOf(line))
  }
  return blocks
}

/** A code block has one language: the first one its lines carry, as the serializer writes it. */
internal fun codeLanguageOf(lines: List<BlockRange>): String = lines.firstOrNull { it.language.isNotEmpty() }?.language.orEmpty()
