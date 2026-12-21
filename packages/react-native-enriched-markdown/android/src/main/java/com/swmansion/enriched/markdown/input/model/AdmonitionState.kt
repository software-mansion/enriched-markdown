package com.swmansion.enriched.markdown.input.model

data class AdmonitionState(
  val isActive: Boolean = false,
  val type: String = AdmonitionKind.NOTE.jsName,
)
