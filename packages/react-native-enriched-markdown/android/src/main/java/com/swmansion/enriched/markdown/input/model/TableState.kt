package com.swmansion.enriched.markdown.input.model

data class TableState(
  val isActive: Boolean = false,
  val row: Int = 0,
  val column: Int = 0,
  val alignment: String = TableAlignment.NONE.jsName,
)
