package com.swmansion.enriched.markdown.utils.text.view

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.text.Spannable
import android.text.Spanned
import android.view.ActionMode
import android.view.Menu
import android.view.MenuItem
import android.view.ViewParent
import android.widget.TextView
import com.swmansion.enriched.markdown.EnrichedMarkdown
import com.swmansion.enriched.markdown.plugin.InternalPluginApi
import com.swmansion.enriched.markdown.plugin.readableText
import com.swmansion.enriched.markdown.spans.ImageSpan
import com.swmansion.enriched.markdown.styles.StyleConfig
import com.swmansion.enriched.markdown.utils.common.layout.isLayoutRTL
import com.swmansion.enriched.markdown.utils.text.conversion.HTMLGenerator
import com.swmansion.enriched.markdown.utils.text.conversion.MarkdownExtractor

private const val MENU_ITEM_COPY_MARKDOWN = 1000
private const val MENU_ITEM_COPY_IMAGE_URL = 1001

internal const val DEFAULT_COPY_AS_MARKDOWN_LABEL = "Copy as Markdown"

data class SelectionMenuConfig(
  val copyAsMarkdown: Boolean = true,
  val copyImageUrl: Boolean = true,
  val copyAsMarkdownLabel: String = "",
) {
  val resolvedCopyAsMarkdownLabel: String
    get() = copyAsMarkdownLabel.ifEmpty { DEFAULT_COPY_AS_MARKDOWN_LABEL }
}

/**
 * A segment view with a copy menu of its own. [EnrichedMarkdown.setSelectionMenuConfig] hands a new
 * config to every segment view implementing this, a plugin's included, without rebuilding them.
 */
@InternalPluginApi
interface SelectionMenuConfigurable {
  var selectionMenuConfig: SelectionMenuConfig
}

/**
 * Creates an ActionMode.Callback that adds custom copy options and
 * overrides the default "Copy" action to include HTML for rich text support.
 */
fun createSelectionActionModeCallback(
  textView: TextView,
  getCustomItemTexts: () -> List<String> = { emptyList() },
  getSelectionMenuConfig: () -> SelectionMenuConfig = { SelectionMenuConfig() },
  onCustomItemPress: (itemText: String, selectedText: String, selectionStart: Int, selectionEnd: Int) -> Unit =
    { _, _, _, _ -> },
): ActionMode.Callback =
  object : ActionMode.Callback {
    override fun onCreateActionMode(
      mode: ActionMode?,
      menu: Menu?,
    ): Boolean = true

    override fun onPrepareActionMode(
      mode: ActionMode?,
      menu: Menu?,
    ): Boolean {
      if (menu == null) return false

      menu.removeItem(MENU_ITEM_COPY_MARKDOWN)
      menu.removeItem(MENU_ITEM_COPY_IMAGE_URL)

      val selectionMenuConfig = getSelectionMenuConfig()

      if (
        selectionMenuConfig.copyAsMarkdown &&
        textView.selectionStart >= 0 &&
        textView.selectionEnd > textView.selectionStart
      ) {
        menu.add(Menu.NONE, MENU_ITEM_COPY_MARKDOWN, Menu.NONE, selectionMenuConfig.resolvedCopyAsMarkdownLabel)
      }

      val imageUrls =
        if (selectionMenuConfig.copyImageUrl) {
          textView.getImageUrlsInSelection()
        } else {
          emptyList()
        }
      if (imageUrls.isNotEmpty()) {
        val title =
          if (imageUrls.size == 1) {
            "Copy Image URL"
          } else {
            "Copy ${imageUrls.size} Image URLs"
          }
        menu.add(Menu.NONE, MENU_ITEM_COPY_IMAGE_URL, Menu.NONE, title)
      }

      return true
    }

    override fun onActionItemClicked(
      mode: ActionMode?,
      item: MenuItem?,
    ): Boolean {
      val itemId = item?.itemId ?: return false

      when (itemId) {
        android.R.id.copy -> {
          textView.copyWithHTML()
          mode?.finish()
          return true
        }

        MENU_ITEM_COPY_MARKDOWN -> {
          textView.copyMarkdownToClipboard()
          mode?.finish()
          return true
        }

        MENU_ITEM_COPY_IMAGE_URL -> {
          textView.copyImageUrlsToClipboard()
          mode?.finish()
          return true
        }
      }

      return false
    }

    override fun onDestroyActionMode(mode: ActionMode?) {}
  }

/** Copies selection as both plain text and HTML with inline styles. */
private fun TextView.copyWithHTML() {
  val start = selectionStart
  val end = selectionEnd
  if (start < 0 || end < 0 || start >= end) return

  val spannable = text as? Spannable ?: return
  val selectedText = spannable.subSequence(start, end)
  val plainText = (selectedText as? Spanned)?.readableText() ?: selectedText.toString()

  val styleConfig = findParentMarkdownStyle()
  val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

  if (styleConfig != null && selectedText is Spannable) {
    val displayMetrics = context.resources.displayMetrics
    val isRTL = context.resources.isLayoutRTL()
    val html =
      HTMLGenerator.generateHTML(
        selectedText,
        styleConfig,
        displayMetrics.scaledDensity,
        displayMetrics.density,
        isRTL,
      )
    clipboard.setPrimaryClip(ClipData.newHtmlText("EnrichedMarkdown", plainText, html))
  } else {
    clipboard.setPrimaryClip(ClipData.newPlainText("Text", plainText))
  }
}

private fun TextView.findParentMarkdownStyle(): StyleConfig? {
  var current: ViewParent? = parent
  while (current != null) {
    if (current is EnrichedMarkdown) return current.markdownStyle
    current = current.parent
  }
  return null
}

private fun TextView.copyMarkdownToClipboard() {
  val markdown = MarkdownExtractor.getMarkdownForSelection(this) ?: return
  val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
  clipboard.setPrimaryClip(ClipData.newPlainText("Markdown", markdown))
}

private fun TextView.getImageUrlsInSelection(): List<String> {
  val start = selectionStart
  val end = selectionEnd
  if (start < 0 || end < 0 || start >= end) return emptyList()

  val spannable = text as? Spannable ?: return emptyList()
  return spannable
    .getSpans(start, end, ImageSpan::class.java)
    .mapNotNull { it.imageUrl }
    .filter { it.startsWith("http://") || it.startsWith("https://") }
}

private fun TextView.copyImageUrlsToClipboard() {
  val urls = getImageUrlsInSelection()
  if (urls.isEmpty()) return

  val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
  clipboard.setPrimaryClip(ClipData.newPlainText("Image URLs", urls.joinToString("\n")))
}
