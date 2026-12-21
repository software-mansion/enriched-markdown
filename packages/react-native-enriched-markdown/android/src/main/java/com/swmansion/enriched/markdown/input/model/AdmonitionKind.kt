package com.swmansion.enriched.markdown.input.model

enum class AdmonitionKind(
  val jsName: String,
) {
  NOTE("note"),
  TIP("tip"),
  IMPORTANT("important"),
  WARNING("warning"),
  CAUTION("caution"),
  ;

  companion object {
    fun fromLevel(level: Int): AdmonitionKind = entries.getOrElse(level) { NOTE }

    fun fromName(name: String?): AdmonitionKind = entries.firstOrNull { it.jsName == name } ?: NOTE

    fun fromMarker(marker: CharSequence): AdmonitionKind? {
      if (marker.length < 4 || !marker.startsWith("[!") || !marker.endsWith("]")) return null
      val word = marker.subSequence(2, marker.length - 1)
      return entries.firstOrNull { it.jsName.contentEquals(word, ignoreCase = true) }
    }
  }
}
