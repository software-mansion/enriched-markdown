package com.swmansion.enriched.markdown.input

import android.graphics.Bitmap
import com.swmansion.enriched.markdown.input.spans.InputImageLoader
import com.swmansion.enriched.markdown.utils.text.ImageDownloader
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class InputImageLoaderTest {
  private val requests = mutableListOf<Pair<String, (Bitmap?) -> Unit>>()
  private val defaultRemoteLoader = ImageDownloader.remoteLoader
  private val loader = InputImageLoader(RuntimeEnvironment.getApplication()) { }

  @Before
  fun setUp() {
    ImageDownloader.remoteLoader = { _, url, _, onLoaded -> requests.add(url to onLoaded) }
  }

  @After
  fun tearDown() {
    ImageDownloader.remoteLoader = defaultRemoteLoader
  }

  private fun url(index: Int) = "https://x.dev/$index.png"

  private fun imagesInUse() = (1..MANY_IMAGES).map { loader.image(url(it), BOX_SIZE) }

  @Test
  fun keepsOneImagePerUrlHoweverManyAreInUse() {
    val images = imagesInUse()

    val sameImages = imagesInUse()

    assertEquals(MANY_IMAGES, requests.size)
    assertTrue(images.indices.all { images[it] === sameImages[it] })
  }

  @Test
  fun requestsAFailedImageAgainHoweverManyAreInUse() {
    val images = imagesInUse()
    requests.first().second(null)
    assertTrue(images.first().hasFailed)

    loader.retryFailedImages()
    requests.last().second(Bitmap.createBitmap(10, 10, Bitmap.Config.ARGB_8888))

    assertEquals(MANY_IMAGES + 1, requests.size)
    assertEquals(url(1), requests.last().first)
    assertFalse(images.first().hasFailed)
    assertNotNull(images.first().bitmap)
  }

  private companion object {
    const val MANY_IMAGES = 200
    const val BOX_SIZE = 24
  }
}
