package com.swmansion.enriched.markdown.parser

data class MarkdownASTNode(
  val type: NodeType,
  val content: String = "",
  val attributes: Map<String, String> = emptyMap(),
  val children: List<MarkdownASTNode> = emptyList(),
) {
  enum class NodeType {
    Document,
    Paragraph,
    Text,
    Link,
    Heading,
    LineBreak,
    Strong,
    Emphasis,
    Strikethrough,
    Underline,
    Code,
    Image,
    Blockquote,
    UnorderedList,
    OrderedList,
    ListItem,
    CodeBlock,
    ThematicBreak,
    Table,
    TableHead,
    TableBody,
    TableRow,
    TableHeaderCell,
    TableCell,
    LatexMathInline,
    LatexMathDisplay,
    Spoiler,
    Superscript,
    Subscript,
    Highlight,
    SoftBreak,
    BlankLine,
    Admonition,

    /** A `<video src>` block. There is no player yet, so it shows nothing, as on iOS. */
    Video,
    ;

    companion object {
      /**
       * Called from JNI with the C++ node type. A type this enum does not know yet becomes a
       * [Document], which shows only its children: throwing here would lose the whole text.
       */
      @JvmStatic
      @JvmName("fromOrdinal")
      internal fun fromOrdinal(ordinal: Int): NodeType = entries.getOrElse(ordinal) { Document }
    }
  }

  fun getAttribute(key: String): String? = attributes[key]
}
