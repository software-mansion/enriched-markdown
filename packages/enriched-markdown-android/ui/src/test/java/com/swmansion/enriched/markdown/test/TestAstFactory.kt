package com.swmansion.enriched.markdown.test

import com.swmansion.enriched.markdown.parser.MarkdownASTNode
import com.swmansion.enriched.markdown.parser.MarkdownASTNode.NodeType

object TestAstFactory {
  fun document(vararg children: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.Document, children = children.toList())

  fun paragraph(vararg children: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.Paragraph, children = children.toList())

  fun text(content: String): MarkdownASTNode = MarkdownASTNode(NodeType.Text, content = content)

  fun strong(vararg children: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.Strong, children = children.toList())

  fun emphasis(vararg children: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.Emphasis, children = children.toList())

  fun strikethrough(vararg children: MarkdownASTNode): MarkdownASTNode =
    MarkdownASTNode(NodeType.Strikethrough, children = children.toList())

  fun underline(vararg children: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.Underline, children = children.toList())

  fun highlight(vararg children: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.Highlight, children = children.toList())

  fun superscript(vararg children: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.Superscript, children = children.toList())

  fun subscript(vararg children: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.Subscript, children = children.toList())

  /** Concealed inline text, `||like this||`. */
  fun spoiler(vararg children: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.Spoiler, children = children.toList())

  fun link(
    url: String,
    vararg children: MarkdownASTNode,
  ): MarkdownASTNode =
    MarkdownASTNode(
      type = NodeType.Link,
      attributes = mapOf("url" to url),
      children = children.toList(),
    )

  fun heading(
    level: Int,
    vararg children: MarkdownASTNode,
  ): MarkdownASTNode =
    MarkdownASTNode(
      type = NodeType.Heading,
      attributes = mapOf("level" to level.toString()),
      children = children.toList(),
    )

  fun code(content: String): MarkdownASTNode = MarkdownASTNode(NodeType.Code, children = listOf(text(content)))

  /** A fenced code block; [language] is the info string's first word, as md4c reports it. */
  fun codeBlock(
    content: String,
    language: String? = null,
  ): MarkdownASTNode =
    MarkdownASTNode(
      type = NodeType.CodeBlock,
      attributes = language?.let { mapOf("language" to it) }.orEmpty(),
      children = listOf(text(content)),
    )

  fun blockquote(vararg children: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.Blockquote, children = children.toList())

  /** A GitHub alert, e.g. `> [!NOTE]`. [type] is the lowercase name md4c reports. */
  fun admonition(
    type: String,
    vararg children: MarkdownASTNode,
  ): MarkdownASTNode =
    MarkdownASTNode(
      type = NodeType.Admonition,
      attributes = mapOf("admonitionType" to type),
      children = children.toList(),
    )

  fun unorderedList(vararg items: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.UnorderedList, children = items.toList())

  fun orderedList(vararg items: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.OrderedList, children = items.toList())

  /** The parser only sets `start` when the first number isn't 1. */
  fun orderedList(
    start: Int,
    vararg items: MarkdownASTNode,
  ): MarkdownASTNode =
    MarkdownASTNode(
      NodeType.OrderedList,
      children = items.toList(),
      attributes = if (start != 1) mapOf("start" to start.toString()) else emptyMap(),
    )

  fun listItem(vararg children: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.ListItem, children = children.toList())

  /** A GFM task-list item — what md4c produces for `- [ ]` / `- [x]`. */
  fun taskListItem(
    checked: Boolean,
    vararg children: MarkdownASTNode,
  ): MarkdownASTNode =
    MarkdownASTNode(
      type = NodeType.ListItem,
      attributes = mapOf("isTask" to "true", "taskChecked" to checked.toString()),
      children = children.toList(),
    )

  fun image(
    url: String,
    alt: String = "",
  ): MarkdownASTNode =
    MarkdownASTNode(
      type = NodeType.Image,
      attributes = mapOf("url" to url),
      children = if (alt.isEmpty()) emptyList() else listOf(text(alt)),
    )

  /** A `<video src>` block. */
  fun video(url: String): MarkdownASTNode = MarkdownASTNode(NodeType.Video, attributes = mapOf("url" to url))

  fun thematicBreak(): MarkdownASTNode = MarkdownASTNode(NodeType.ThematicBreak)

  fun table(
    head: MarkdownASTNode? = null,
    body: MarkdownASTNode? = null,
  ): MarkdownASTNode = MarkdownASTNode(NodeType.Table, children = listOfNotNull(head, body))

  fun tableHead(vararg rows: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.TableHead, children = rows.toList())

  fun tableBody(vararg rows: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.TableBody, children = rows.toList())

  fun tableRow(vararg cells: MarkdownASTNode): MarkdownASTNode = MarkdownASTNode(NodeType.TableRow, children = cells.toList())

  fun tableHeaderCell(
    align: String = "default",
    vararg children: MarkdownASTNode,
  ): MarkdownASTNode =
    MarkdownASTNode(
      type = NodeType.TableHeaderCell,
      attributes = mapOf("align" to align),
      children = children.toList(),
    )

  fun tableCell(
    align: String = "default",
    vararg children: MarkdownASTNode,
  ): MarkdownASTNode =
    MarkdownASTNode(
      type = NodeType.TableCell,
      attributes = mapOf("align" to align),
      children = children.toList(),
    )

  fun latexMathInline(content: String): MarkdownASTNode = MarkdownASTNode(NodeType.LatexMathInline, content = content)

  fun latexMathDisplay(content: String): MarkdownASTNode = MarkdownASTNode(NodeType.LatexMathDisplay, content = content)

  fun softBreak(): MarkdownASTNode = MarkdownASTNode(NodeType.SoftBreak)

  fun lineBreak(): MarkdownASTNode = MarkdownASTNode(NodeType.LineBreak)
}
