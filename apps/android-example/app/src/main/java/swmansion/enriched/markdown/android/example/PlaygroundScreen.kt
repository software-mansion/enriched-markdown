package swmansion.enriched.markdown.android.example

import android.content.Context
import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import com.swmansion.enriched.markdown.compose.AdmonitionTitles
import com.swmansion.enriched.markdown.compose.EnrichedMarkdownText
import com.swmansion.enriched.markdown.compose.MarkdownOptions
import java.io.File

private fun assetImageUri(
  context: Context,
  assetName: String,
): String {
  val dest = File(context.cacheDir, assetName)
  if (!dest.exists()) {
    context.assets.open(assetName).use { input ->
      dest.outputStream().use { output -> input.copyTo(output) }
    }
  }
  return "file://${dest.absolutePath}"
}

@Composable
fun PlaygroundScreen(modifier: Modifier = Modifier) {
  val context = androidx.compose.ui.platform.LocalContext.current
  var markdown by remember { mutableStateOf("") }
  var underlineEnabled by remember { mutableStateOf(true) }
  var setMarkdownModalVisible by remember { mutableStateOf(false) }
  var rawInput by remember { mutableStateOf("") }
  var blockImageUri by remember { mutableStateOf<String?>(null) }
  var inlineImageUri by remember { mutableStateOf<String?>(null) }
  var spoilerOverlay by remember { mutableStateOf(PlaygroundSpoilerOverlay.Particles) }
  var polishAdmonitionTitles by remember { mutableStateOf(false) }

  LaunchedEffect(Unit) {
    blockImageUri = assetImageUri(context, "logo.png")
    inlineImageUri = assetImageUri(context, "logo_icon.png")
  }

  Column(
    modifier =
      modifier
        .fillMaxSize()
        .semantics { testTagsAsResourceId = true }
        .background(Color(0xFFF9FAFB))
        .verticalScroll(rememberScrollState())
        .padding(16.dp)
        .testTag("playground-screen"),
    verticalArrangement = Arrangement.spacedBy(12.dp),
  ) {
    Row(
      modifier = Modifier.fillMaxWidth(),
      horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
      PlaygroundButton(
        label = "Blur",
        onClick = { /* no-op for e2e test parity */ },
        testTag = "blur-button",
      )
      PlaygroundButton(
        label = "Underline",
        onClick = { underlineEnabled = !underlineEnabled },
        testTag = "underline-button",
        isActive = underlineEnabled,
      )
    }

    Row(
      modifier = Modifier.fillMaxWidth(),
      horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
      PlaygroundButton(
        label = "Insert Image",
        onClick = {
          blockImageUri?.let { uri ->
            val imageMarkdown = "![logo]($uri)"
            markdown =
              if (markdown.isNotBlank()) {
                "$markdown\n\n$imageMarkdown"
              } else {
                imageMarkdown
              }
          }
        },
        testTag = "insert-image-button",
      )
      PlaygroundButton(
        label = "Insert Inline Image",
        onClick = {
          inlineImageUri?.let { uri ->
            markdown =
              "Enriched Markdown is a library for ![icon]($uri) React Native."
          }
        },
        testTag = "insert-inline-image-button",
      )
    }

    Row(
      modifier = Modifier.fillMaxWidth(),
      horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
      PlaygroundButton(
        label = "Insert Spoilers",
        onClick = {
          inlineImageUri?.let { uri -> markdown = spoilerSampleMarkdown(uri) }
        },
        testTag = "insert-spoilers-button",
      )
      PlaygroundButton(
        label = "Spoiler: ${spoilerOverlay.label}",
        onClick = { spoilerOverlay = spoilerOverlay.next },
        testTag = "spoiler-overlay-button",
      )
    }

    Row(
      modifier = Modifier.fillMaxWidth(),
      horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
      PlaygroundButton(
        label = "Insert Admonitions",
        onClick = {
          markdown = if (markdown.isNotBlank()) "$markdown\n\n$AdmonitionsMarkdown" else AdmonitionsMarkdown
        },
        testTag = "insert-admonitions-button",
      )
      PlaygroundButton(
        label = "Titles: ${if (polishAdmonitionTitles) "PL" else "EN"}",
        onClick = { polishAdmonitionTitles = !polishAdmonitionTitles },
        testTag = "admonition-titles-button",
        isActive = polishAdmonitionTitles,
      )
    }

    Button(
      onClick = {
        rawInput = ""
        setMarkdownModalVisible = true
      },
      modifier = Modifier.fillMaxWidth().testTag("set-markdown-button"),
      colors =
        ButtonDefaults.buttonColors(
          containerColor = Color(0xFFBEEBD0),
          contentColor = Color(0xFF001A72),
        ),
      shape = RoundedCornerShape(8.dp),
    ) {
      Text(
        text = "Set Raw Markdown",
        fontWeight = FontWeight.SemiBold,
        fontSize = 14.sp,
      )
    }

    Text(
      text = "Preview",
      fontSize = 12.sp,
      fontWeight = FontWeight.SemiBold,
      color = Color(0xFF9CA3AF),
    )

    Surface(
      modifier =
        Modifier
          .fillMaxWidth()
          .border(1.dp, Color(0xFFD1D5DB), RoundedCornerShape(10.dp))
          .testTag("preview-container"),
      shape = RoundedCornerShape(10.dp),
      color = Color.White,
    ) {
      if (markdown.isEmpty()) {
        Text(
          text = "Preview will appear here",
          modifier =
            Modifier
              .padding(14.dp)
              .testTag("preview-empty"),
          color = Color(0xFF9CA3AF),
          fontStyle = androidx.compose.ui.text.font.FontStyle.Italic,
        )
      } else {
        EnrichedMarkdownText(
          markdown = markdown,
          modifier =
            Modifier
              .fillMaxWidth()
              .padding(14.dp)
              .testTag("preview-text"),
          style = PlaygroundMarkdownStyle,
          options =
            MarkdownOptions(
              underline = underlineEnabled,
              superscript = true,
              subscript = true,
              highlight = true,
              admonitions = true,
            ),
          spoilerOverlay = spoilerOverlay.overlay,
          admonitionTitles = if (polishAdmonitionTitles) PolishAdmonitionTitles else AdmonitionTitles.Default,
          onLinkClick = { url ->
            Toast.makeText(context, "Link pressed: $url", Toast.LENGTH_SHORT).show()
          },
        )
      }
    }
  }

  if (setMarkdownModalVisible) {
    Dialog(onDismissRequest = { setMarkdownModalVisible = false }) {
      Surface(
        shape = RoundedCornerShape(topStart = 16.dp, topEnd = 16.dp),
        color = Color.White,
      ) {
        Column(
          modifier =
            Modifier
              .semantics { testTagsAsResourceId = true }
              .padding(16.dp),
          verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
          Text(
            text = "Set Raw Markdown",
            fontSize = 16.sp,
            fontWeight = FontWeight.SemiBold,
          )
          OutlinedTextField(
            value = rawInput,
            onValueChange = { rawInput = it },
            modifier =
              Modifier
                .fillMaxWidth()
                .testTag("set-markdown-input"),
            placeholder = { Text("Paste or type markdown...") },
            minLines = 4,
          )
          Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
          ) {
            TextButton(
              onClick = { setMarkdownModalVisible = false },
              modifier = Modifier.testTag("set-markdown-cancel"),
            ) {
              Text("Cancel")
            }
            Button(
              onClick = {
                markdown = rawInput
                setMarkdownModalVisible = false
              },
              modifier = Modifier.testTag("set-markdown-confirm"),
              colors =
                ButtonDefaults.buttonColors(
                  containerColor = Color(0xFFBEEBD0),
                  contentColor = Color(0xFF001A72),
                ),
            ) {
              Text("Set")
            }
          }
        }
      }
    }
  }
}

private val AdmonitionsMarkdown =
  """
  > [!NOTE]
  > Useful information that users should know, even when skimming content.

  > [!TIP]
  > Helpful advice for doing things better or more easily.

  > [!IMPORTANT]
  > Key information users need to know to achieve their goal.

  > [!WARNING]
  > Urgent info that needs immediate user attention to avoid problems.

  > [!CAUTION]
  > Advises about risks or negative outcomes of certain actions.
  """.trimIndent()

private val PolishAdmonitionTitles =
  AdmonitionTitles(
    note = "Uwaga",
    tip = "Wskazówka",
    important = "Ważne",
    warning = "Ostrzeżenie",
    caution = "Przestroga",
  )

@Composable
private fun RowScope.PlaygroundButton(
  label: String,
  onClick: () -> Unit,
  testTag: String,
  isActive: Boolean = false,
) {
  Button(
    onClick = onClick,
    modifier = Modifier.weight(1f).testTag(testTag),
    colors =
      if (isActive) {
        ButtonDefaults.buttonColors(
          containerColor = Color(0xFFBEEBD0),
          contentColor = Color(0xFF001A72),
        )
      } else {
        ButtonDefaults.buttonColors(
          containerColor = Color(0xFFE5E7EB),
          contentColor = Color(0xFF374151),
        )
      },
    shape = RoundedCornerShape(8.dp),
  ) {
    Text(
      text = label,
      fontWeight = FontWeight.SemiBold,
      fontSize = 13.sp,
    )
  }
}
