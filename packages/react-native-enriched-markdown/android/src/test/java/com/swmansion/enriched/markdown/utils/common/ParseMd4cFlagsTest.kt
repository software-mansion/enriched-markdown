package com.swmansion.enriched.markdown.utils.common

import com.facebook.react.bridge.JavaOnlyMap
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ParseMd4cFlagsTest {
  @Test
  fun spoilersAreParsedUnlessTurnedOff() {
    assertTrue(parseMd4cFlags(null).spoilers)
    assertTrue(parseMd4cFlags(JavaOnlyMap.of("underline", true)).spoilers)
    assertFalse(parseMd4cFlags(JavaOnlyMap.of("spoilers", false)).spoilers)
  }
}
