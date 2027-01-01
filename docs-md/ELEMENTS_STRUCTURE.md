# Element Structure

Markdown elements in `react-native-enriched-markdown` are organized into block and inline categories, each with distinct rendering behaviors.

## Supported Markdown Elements

`react-native-enriched-markdown` supports a comprehensive set of Markdown elements:

### Block Elements

| Element | Syntax | Style Property | Description |
|---------|--------|----------------|-------------|
| Headings | `# H1` to `###### H6` | `h1` - `h6` | Six levels of headings |
| Paragraphs | Plain text | `paragraph` | Default text container |
| Blockquotes | `> Quote` | `blockquote` | Quoted content with accent bar, unlimited nesting; with `flavor="github"` rendered as a recursive block container (own padding/background box, and quoted code blocks/tables become real nested block components) |
| Code Blocks | ` ``` code ``` ` | `codeBlock` | Multi-line code containers; with `flavor="github"` rendered as a block component with a language header and copy-code button |
| Unordered Lists | `- Item`, `* Item`, or `+ Item` | `list` | Bullet lists with unlimited nesting |
| Ordered Lists | `1. Item` | `list` | Numbered lists with unlimited nesting |
| Task Lists | `- [x] Done`, `- [ ] Todo` | `taskList` | Interactive checkboxes (requires `flavor="github"`) |
| Thematic Break | `---`, `***`, or `___` | `thematicBreak` | Horizontal rule separator |
| Images | `![alt](url)` | `image` | Block-level images with spacing |
| Videos | `<video src="url">` | `video` | Native video player via HTML `<video>` tag (requires `flavor="github"`; on by default, excluded from the build with `"enriched-markdown": { "enableVideo": false }` in `package.json`) |
| Tables | `| col | col |` | `table` | GFM tables with alignment support (requires `flavor="github"`) |
| Math Block | `$$...$$` | `math` | Block-level LaTeX math (display equations) (requires `flavor="github"`) |
| Admonitions | `> [!NOTE]`, `> [!TIP]`, `> [!IMPORTANT]`, `> [!WARNING]`, `> [!CAUTION]` | `blockquote.admonitions` | GitHub alert callouts (requires `flavor="github"`; `md4cFlags.admonitions`, on by default) |

### Inline Elements

| Element | Syntax | Style Property | Inherits From | Adds |
|---------|--------|----------------|---------------|------|
| Bold | `**text**` or `__text__` | `strong` | Parent block | Bold weight, optional color |
| Italic | `*text*` or `_text_` | `em` | Parent block | Italic style, optional color |
| Underline | `_text_` | `underline` | Parent block | Underline with custom color (color on iOS and web; requires `md4cFlags`) |
| Strikethrough | `~~text~~` (or `~text~`) | `strikethrough` | Parent block | Strike line with custom color (color on iOS and web; requires `flavor="github"` or `md4cFlags={{ strikethrough: true }}`) |
| Bold + Italic | `***text***`, `___text___`, etc. | `strong` + `em` | Parent block | Combined emphasis |
| Links | `[text](url)` | `link` | Parent block | Optional font family, color, underline |
| Inline Code | `` `code` `` | `code` | Parent block | Monospace font, background, optional fontSize |
| Inline Images | `![alt](url)` | `inlineImage` | N/A | Inline images within text flow |
| Inline Math | `$...$` | `inlineMath` | Parent block | LaTeX math rendered within the text flow |
| Spoiler | `\|\|text\|\|` | `spoiler` | Parent block | Text concealed behind animated particle overlay, tap to reveal. Can wrap inline text or entire blocks (e.g. a full paragraph) |
| Superscript | `^text^` | `superscript` | Parent block | Raised text at a reduced font size (requires `md4cFlags={{ superscript: true }}`) |
| Subscript | `~text~` | `subscript` | Parent block | Lowered text at a reduced font size (requires `md4cFlags={{ subscript: true }}`) |
| Highlight | `==text==` | `highlight` | Parent block | Highlighted text (requires `md4cFlags={{ highlight: true }}`) |

> **Note:** Spoiler syntax (`||text||`) is enabled by default. Any double-pipe delimiters in your content will be parsed as spoilers — for example, `a || b || c` would render `b` as a spoiler span rather than plain text. Turn it off with `md4cFlags={{ spoilers: false }}`.

> **Note:** Underscore syntax (`__text__`, `_text_`) works for bold/italic by default. Enable underline via `md4cFlags={{ underline: true }}` to treat `_text_` as underline instead of emphasis.

> **Note:** Single and double tildes are strikethrough under `flavor="github"` or with `md4cFlags={{ strikethrough: true }}`; otherwise CommonMark renders them literally. Enabling subscript (`md4cFlags={{ subscript: true }}`) changes the behaviour of single tildes — `~text~` becomes subscript instead of strikethrough. Double tildes (`~~text~~`) are not affected by the subscript flag.

### Nested Lists Example

```markdown
- First level
  - Second level
    - Third level
      - Fourth level (unlimited depth!)

1. First item
   1. Nested numbered
      1. Deep nested
   2. Another nested
2. Second item
```

### Lists with Block Content Example

List items can contain block elements — fenced code blocks, nested lists, and multiple paragraphs:

````markdown
1. Install via npm:

   ```
   npm install
   ```

2. Verify the connection.
````

Code blocks indent to the item's content column, and the marker is drawn next to the first line even when a code block or nested list is the item's first child.

### Nested Blockquotes Example

```markdown
> Level 1 quote
> > Level 2 nested
> > > Level 3 nested (unlimited depth!)
```

### Superscript and Subscript Examples

```markdown
E = mc^2^

H~2~O   H~2~SO~4~

^14^C dating  (isotope notation)

H~3~O^+^  (mixed superscript and subscript)
```

> Superscript and subscript can be nested inside other inline elements such as bold, italic, and links. They cannot be nested inside each other.

## Block vs Inline Elements

Markdown elements are divided into two categories:

### Block Elements

Block elements are structural containers that define the layout and establish their own typography context.

### Inline Elements

Inline elements modify text within blocks and apply additional styling on top of the block's typography.

## Line Breaks

Newlines follow standard CommonMark semantics by default:

- **Blank line**: Starts a new paragraph.
- **Single newline (soft break)**: Renders as a space — consecutive lines flow together into one wrapped paragraph, matching how GitHub and other CommonMark renderers display Markdown.
- **Hard break**: Ends a line with two spaces or a backslash to force a line break within the paragraph.

```markdown
This line and
this line render as one continuous sentence.

A blank line starts a new paragraph.

Two trailing spaces  
or a trailing backslash\
force a line break within the paragraph.
```

### Preserving single newlines

When displaying content authored in `EnrichedMarkdownTextInput`, pressing Enter produces a single newline in the serialized markdown. By default, `EnrichedMarkdownText` collapses these to spaces (per CommonMark). To preserve them as visible line breaks, enable the `hardSoftBreaks` flag:

```tsx
<EnrichedMarkdownText
  markdown={markdownFromInput}
  md4cFlags={{ hardSoftBreaks: true }}
/>
```

This forces the parser to treat every soft break as a hard break, so single newlines render as line breaks on all platforms.

### Blank Lines

By default, CommonMark collapses any run of consecutive blank lines between two blocks into a single paragraph break, so pressing Enter several times renders the same as pressing it once. To keep the extra spacing, enable the `preserveBlankLines` flag:

```tsx
<EnrichedMarkdownText
  markdown={markdownFromInput}
  markdownStyle={{ paragraph: { marginTop: 0, marginBottom: 0 } }}
  md4cFlags={{ preserveBlankLines: true }}
/>
```

Each blank line in the source renders as one empty line, so the output keeps the exact number of blank lines that were typed - four blank lines between two paragraphs render as four empty lines. This makes `EnrichedMarkdownText` reproduce content authored in `EnrichedMarkdownTextInput` line for line, which is useful for chat-style apps.

> [!NOTE]
> Paragraph margins stack on top of the blank-line spacing. Set `paragraph.marginTop` and `paragraph.marginBottom` to `0` in `markdownStyle` so that spacing is driven purely by blank lines; otherwise even a standard single-blank-line paragraph break will render with extra height.

## Images: Block vs Inline

Images are automatically detected as block or inline based on context:

- **Block images**: When an image is the only content in a paragraph (standalone), it's treated as a block image and uses block-level spacing
- **Inline images**: When an image appears alongside other text content, it's treated as inline: it sits in the text flow, centred on the text's cap height, in a square of `inlineImage.size`. The image is scaled up or down to fit inside that square, keeping its proportions, so it is never distorted or cropped

You don't need to specify which type—the renderer automatically determines this based on the image's position in the content. Note that a single newline doesn't split a paragraph, so an image on its own source line directly below text is still inline; separate it with a blank line to make it a block image.

Images also render inside GFM table cells, following the same block/inline detection and honoring the `image` styles (`aspectRatio`, `maxHeight`, `height`).

## Videos

Videos are embedded using the standard HTML `<video>` tag, which is the most common way to include video in markdown:

```markdown
<video src="https://example.com/ocean.mp4"></video>
```

The parser recognizes block-level `<video>` tags and renders them as native video players. Other HTML tags are silently ignored — only `<video>` is allowlisted. Inline HTML remains disabled.

> **Note:** HTML attributes like `width`, `height`, `controls`, `autoplay`, etc. on the `<video>` tag are ignored — only `src` is used. All video styling (dimensions, aspect ratio, border radius, margins, background color) is controlled via the `markdownStyle.video` prop. See [Style Properties Reference](./STYLES.md#video-specific).

Video requires:
- `flavor="github"` for native segment rendering
- `enableVideo` in your app's `package.json` `"enriched-markdown"` config (enabled by default)

On iOS, videos render via `AVPlayerViewController`; on Android, via ExoPlayer (`PlayerView`). On web, videos render as `<video>` elements with native browser controls.

> [!NOTE]
> Videos inside **blockquotes** and **admonitions** are fully supported. Videos inside **lists** are currently promoted out of the list and rendered as standalone blocks above the remaining list items — the list bullet/marker is not shown for video items. This behavior may change in a future release.

## Nested Elements

Some elements support unlimited nesting depth with automatic indentation:

- **Blockquotes**: Each level adds a new accent bar
- **Unordered Lists**: Each level indents with `marginLeft`
- **Ordered Lists**: Each level indents and maintains separate numbering
