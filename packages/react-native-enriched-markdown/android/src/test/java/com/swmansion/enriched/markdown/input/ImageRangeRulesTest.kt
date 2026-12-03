package com.swmansion.enriched.markdown.input

import com.swmansion.enriched.markdown.input.formatting.FormattingStore
import com.swmansion.enriched.markdown.input.model.FormattingRange
import com.swmansion.enriched.markdown.input.model.IMAGE_PLACEHOLDER
import com.swmansion.enriched.markdown.input.model.StyleType
import org.junit.Assert.assertEquals
import org.junit.Test

class ImageRangeRulesTest {
  private val store = FormattingStore()

  private fun image(
    start: Int,
    url: String = "u",
    alt: String = "a",
  ) = FormattingRange(StyleType.IMAGE, start, start + 1, url, alt)

  private fun bounds(type: StyleType) = store.allRanges.filter { it.type == type }.map { it.start to it.end }

  private fun images() = bounds(StyleType.IMAGE)

  @Test
  fun keepsAdjacentImagesWithTheSameUrlApart() {
    store.addRange(image(0))
    store.addRange(image(1))
    assertEquals(listOf(0 to 1, 1 to 2), images())

    store.adjustForEdit(2, 0, 1, "$IMAGE$IMAGE!")
    assertEquals(listOf(0 to 1, 1 to 2), images())
  }

  @Test
  fun keepsImagesApartWhenADeletionLeavesThemAdjacent() {
    store.setRanges(listOf(image(0), image(2)))

    store.adjustForEdit(1, 1, 0, "$IMAGE$IMAGE")

    assertEquals(listOf(0 to 1, 1 to 2), images())
  }

  @Test
  fun replacesTheImageAlreadyAtAPosition() {
    store.addRange(image(0, url = "u"))
    store.addRange(image(0, url = "v", alt = "b"))

    assertEquals(listOf(0 to 1), images())
    assertEquals("v", store.allRanges.single().url)
    assertEquals("b", store.allRanges.single().alt)
  }

  @Test
  fun shiftsAnImageWithoutGrowingItWhenTextIsTypedBeforeIt() {
    store.setRanges(listOf(image(0)))

    store.adjustForEdit(0, 0, 2, "ab$IMAGE")

    assertEquals(listOf(2 to 3), images())
  }

  @Test
  fun doesNotGrowAnImageWhenTextIsTypedAfterIt() {
    store.setRanges(listOf(image(0)))

    store.adjustForEdit(1, 0, 2, "${IMAGE}ab")

    assertEquals(listOf(0 to 1), images())
  }

  @Test
  fun doesNotGrowAnImageWhenTheTextBeforeItIsReplaced() {
    store.setRanges(listOf(image(1)))

    store.adjustForEdit(0, 1, 3, "xyz$IMAGE")

    assertEquals(listOf(3 to 4), images())
  }

  @Test
  fun doesNotGrowAnImageWhenTheTextAfterItIsReplaced() {
    store.setRanges(listOf(image(0)))

    store.adjustForEdit(1, 1, 3, "${IMAGE}xyz")

    assertEquals(listOf(0 to 1), images())
  }

  @Test
  fun removesAnImageWhenItsCharacterIsDeleted() {
    store.setRanges(listOf(image(1)))

    store.adjustForEdit(1, 1, 0, "ab")

    assertEquals(emptyList<Pair<Int, Int>>(), images())
  }

  @Test
  fun removesAnImageWhenItsCharacterIsReplaced() {
    store.setRanges(listOf(image(1)))

    store.adjustForEdit(1, 1, 2, "axyb")

    assertEquals(emptyList<Pair<Int, Int>>(), images())
  }

  @Test
  fun removesAnImageWhenASelectionAroundItIsReplaced() {
    store.setRanges(listOf(image(1)))

    store.adjustForEdit(0, 3, 1, "x")

    assertEquals(emptyList<Pair<Int, Int>>(), images())
  }

  @Test
  fun dropsAnImageThatNoLongerCoversExactlyOnePlaceholder() {
    store.setRanges(
      listOf(
        image(0),
        FormattingRange(StyleType.IMAGE, 1, 3, "wide", "a"),
        image(3, url = "text"),
        image(9, url = "outside"),
      ),
    )

    store.adjustForEdit(4, 0, 1, "$IMAGE${IMAGE}ab!")

    assertEquals(listOf(0 to 1), images())
  }

  @Test
  fun letsOtherStylesCoverAnImageAndGrowAroundIt() {
    store.setRanges(listOf(FormattingRange(StyleType.BOLD, 0, 3), image(1)))

    store.adjustForEdit(2, 0, 1, "a${IMAGE}xb")

    assertEquals(listOf(0 to 4), bounds(StyleType.BOLD))
    assertEquals(listOf(1 to 2), images())
  }

  @Test
  fun keepsAnImageWhenTheStyleOverItIsRemoved() {
    store.setRanges(listOf(FormattingRange(StyleType.BOLD, 0, 3), image(1)))

    store.removeType(StyleType.BOLD, 0, 3)

    assertEquals(emptyList<Pair<Int, Int>>(), bounds(StyleType.BOLD))
    assertEquals(listOf(1 to 2), images())
    assertEquals("a", store.allRanges.single().alt)
  }

  companion object {
    private const val IMAGE = IMAGE_PLACEHOLDER
  }
}
