package com.swmansion.enriched.markdown.parser

import com.swmansion.enriched.markdown.parser.MarkdownASTNode.NodeType
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File

class NodeTypeTest {
  /** The bridge passes a node type as its number, so both lists need the same names in the same order. */
  @Test
  fun kotlinAndNativeNodeTypesAreTheSame() {
    val header = File(requireNotNull(System.getProperty("nodeTypesHeader"))).readText()
    val body = requireNotNull(Regex("""enum class NodeType\s*\{([^}]*)\}""").find(header)).groupValues[1]
    val native =
      body
        .replace(Regex("//.*"), "")
        .split(",")
        .map { it.trim() }
        .filter { it.isNotEmpty() }

    assertEquals(native, NodeType.entries.map { it.name })
  }

  @Test
  fun aTypeKotlinDoesNotKnowShowsItsChildren() {
    assertEquals(NodeType.Document, NodeType.fromOrdinal(NodeType.entries.size))
    assertEquals(NodeType.Document, NodeType.fromOrdinal(-1))
    NodeType.entries.forEach { assertEquals(it, NodeType.fromOrdinal(it.ordinal)) }
  }

  /** JNI finds this function by its name and signature, which no compiler checks. */
  @Test
  fun theFunctionThatTheBridgeCallsIsThere() {
    val method = NodeType::class.java.getMethod("fromOrdinal", Int::class.javaPrimitiveType)

    assertEquals(NodeType.Video, method.invoke(null, NodeType.Video.ordinal))
    assertEquals(NodeType.Document, method.invoke(null, NodeType.entries.size))
  }
}
