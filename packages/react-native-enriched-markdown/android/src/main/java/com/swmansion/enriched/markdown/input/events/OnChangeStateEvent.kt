package com.swmansion.enriched.markdown.input.events

import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.WritableMap
import com.facebook.react.uimanager.events.Event
import com.swmansion.enriched.markdown.input.model.AdmonitionState
import com.swmansion.enriched.markdown.input.model.CodeBlockState
import com.swmansion.enriched.markdown.input.model.TableState
import com.swmansion.enriched.markdown.input.model.TaskListState

class OnChangeStateEvent(
  surfaceId: Int,
  viewId: Int,
  private val isBold: Boolean,
  private val isItalic: Boolean,
  private val isUnderline: Boolean,
  private val isStrikethrough: Boolean,
  private val isSpoiler: Boolean,
  private val isLink: Boolean,
  private val linkDestination: String,
  private val headingLevel: Int,
  private val isUnorderedList: Boolean,
  private val unorderedListDepth: Int,
  private val isOrderedList: Boolean,
  private val orderedListDepth: Int,
  private val isBlockquote: Boolean,
  internal val admonition: AdmonitionState,
  private val codeBlock: CodeBlockState,
  private val taskList: TaskListState,
  internal val table: TableState,
) : Event<OnChangeStateEvent>(surfaceId, viewId) {
  override fun getEventName(): String = EVENT_NAME

  override fun getEventData(): WritableMap =
    Arguments.createMap().apply {
      putMap(
        "bold",
        Arguments.createMap().apply { putBoolean("isActive", isBold) },
      )
      putMap(
        "italic",
        Arguments.createMap().apply { putBoolean("isActive", isItalic) },
      )
      putMap(
        "underline",
        Arguments.createMap().apply { putBoolean("isActive", isUnderline) },
      )
      putMap(
        "strikethrough",
        Arguments.createMap().apply { putBoolean("isActive", isStrikethrough) },
      )
      putMap(
        "spoiler",
        Arguments.createMap().apply { putBoolean("isActive", isSpoiler) },
      )
      putMap(
        "link",
        Arguments.createMap().apply {
          putBoolean("isActive", isLink)
          putString("destination", linkDestination)
        },
      )
      putMap(
        "heading",
        Arguments.createMap().apply {
          putBoolean("isActive", headingLevel > 0)
          putInt("level", headingLevel)
        },
      )
      putMap(
        "unorderedList",
        Arguments.createMap().apply {
          putBoolean("isActive", isUnorderedList)
          putInt("depth", unorderedListDepth)
        },
      )
      putMap(
        "orderedList",
        Arguments.createMap().apply {
          putBoolean("isActive", isOrderedList)
          putInt("depth", orderedListDepth)
        },
      )
      putMap(
        "blockquote",
        Arguments.createMap().apply { putBoolean("isActive", isBlockquote) },
      )
      putMap("admonition", admonition.toWritableMap())
      putMap("codeBlock", codeBlock.toWritableMap())
      putMap("taskList", taskList.toWritableMap())
      putMap("table", table.toWritableMap())
    }

  companion object {
    const val EVENT_NAME = "onChangeState"
  }
}

internal fun AdmonitionState.toWritableMap(): WritableMap =
  Arguments.createMap().apply {
    putBoolean("isActive", isActive)
    putString("type", type)
  }

internal fun CodeBlockState.toWritableMap(): WritableMap =
  Arguments.createMap().apply {
    putBoolean("isActive", isActive)
    putString("language", language)
  }

internal fun TaskListState.toWritableMap(): WritableMap =
  Arguments.createMap().apply {
    putBoolean("isActive", isActive)
    putInt("depth", depth)
    putBoolean("checked", checked)
  }

internal fun TableState.toWritableMap(): WritableMap =
  Arguments.createMap().apply {
    putBoolean("isActive", isActive)
    putInt("row", row)
    putInt("column", column)
    putString("alignment", alignment)
  }
