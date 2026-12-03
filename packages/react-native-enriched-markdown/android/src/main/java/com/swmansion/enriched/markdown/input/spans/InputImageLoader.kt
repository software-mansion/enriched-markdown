package com.swmansion.enriched.markdown.input.spans

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.LruCache
import androidx.annotation.VisibleForTesting
import androidx.core.graphics.scale
import com.swmansion.enriched.markdown.utils.text.ImageCache
import com.swmansion.enriched.markdown.utils.text.ImageDownloader
import com.swmansion.enriched.markdown.utils.text.LocalImageLoader
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import kotlin.math.min
import kotlin.math.roundToInt

class InputImage internal constructor(
  val url: String,
) {
  var bitmap: Bitmap? = null
    private set

  var hasFailed: Boolean = false
    private set

  internal fun finishLoading(loaded: Bitmap?) {
    bitmap = loaded
    hasFailed = loaded == null
  }

  internal fun startLoading() {
    hasFailed = false
  }
}

class InputImageLoader(
  private val context: Context,
  private val onImageChanged: (InputImage) -> Unit,
) {
  private val images = LruCache<String, InputImage>(MAX_IMAGES)
  private val mainHandler = Handler(Looper.getMainLooper())
  private var boxSize = 0

  fun image(
    url: String,
    boxSize: Int,
  ): InputImage {
    if (boxSize != this.boxSize) {
      images.evictAll()
      this.boxSize = boxSize
    }
    images.get(url)?.let { return it }

    val image = InputImage(url)
    images.put(url, image)
    var isCreating = true
    request(image, boxSize) { if (!isCreating) onImageChanged(image) }
    isCreating = false
    return image
  }

  fun retryFailedImages() {
    for (image in images.snapshot().values) {
      if (!image.hasFailed || image.url.isEmpty()) continue
      image.startLoading()
      request(image, boxSize) { onImageChanged(image) }
    }
  }

  private fun request(
    image: InputImage,
    boxSize: Int,
    onFinished: () -> Unit,
  ) {
    val finish = { source: Bitmap? ->
      image.finishLoading(source?.let { fittedToBox(it, boxSize) })
      onFinished()
    }
    if (image.url.isEmpty()) {
      finish(null)
      return
    }

    val scheme = Uri.parse(image.url).scheme?.lowercase()
    if (scheme == "http" || scheme == "https") {
      ImageDownloader.download(context, image.url, emptyMap(), finish)
      return
    }

    val cached = ImageCache.getOriginal(image.url)
    if (cached != null) {
      finish(cached)
      return
    }
    localImageExecutor.execute {
      val decoded = LocalImageLoader.load(context, image.url, boxSize * LOCAL_DECODE_SCALE)
      mainHandler.post { finish(decoded) }
    }
  }

  private fun fittedToBox(
    source: Bitmap,
    boxSize: Int,
  ): Bitmap? {
    if (source.width <= 0 || source.height <= 0 || boxSize <= 0) return null
    val scale = min(boxSize.toFloat() / source.width, boxSize.toFloat() / source.height)
    val width = (source.width * scale).roundToInt().coerceIn(1, boxSize)
    val height = (source.height * scale).roundToInt().coerceIn(1, boxSize)
    if (width == source.width && height == source.height) return source
    return try {
      source.scale(width, height)
    } catch (_: OutOfMemoryError) {
      null
    }
  }

  companion object {
    private const val MAX_IMAGES = 128
    private const val LOCAL_DECODE_SCALE = 2

    @VisibleForTesting
    internal var localImageExecutor: Executor = Executors.newSingleThreadExecutor()
  }
}
