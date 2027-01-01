package com.swmansion.enriched.markdown.utils.input

import android.text.InputType

object AutoCapitalizeUtils {
  fun withCapitalization(
    inputType: Int,
    flagName: String?,
  ): Int {
    val flag =
      when (flagName) {
        "sentences" -> InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
        "words" -> InputType.TYPE_TEXT_FLAG_CAP_WORDS
        "characters" -> InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS
        else -> 0
      }

    return (
      inputType and
        InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS.inv() and
        InputType.TYPE_TEXT_FLAG_CAP_WORDS.inv() and
        InputType.TYPE_TEXT_FLAG_CAP_SENTENCES.inv()
    ) or flag
  }
}
