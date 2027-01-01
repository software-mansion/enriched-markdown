package com.swmansion.enriched.markdown.input.model

data class TaskListState(
  val isActive: Boolean = false,
  val depth: Int = 0,
  val checked: Boolean = false,
)
