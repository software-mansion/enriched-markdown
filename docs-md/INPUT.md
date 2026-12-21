# EnrichedMarkdownTextInput

`EnrichedMarkdownTextInput` is a rich text input component that outputs Markdown. It is an uncontrolled input — it doesn't use any state or props to store its value, but instead directly interacts with the underlying platform-specific components. Thanks to this, the component is really performant and simple to use.

It also runs on web, as an editor with a smaller feature set; see [Web Editor](WEB_INPUT.md).

## Usage

Here's a simple example of an input that lets you toggle bold on its text and shows whether bold is currently active via the button color.

```tsx
import { useRef, useState } from 'react';
import { View, Button, StyleSheet } from 'react-native';
import {
  EnrichedMarkdownTextInput,
  type EnrichedMarkdownTextInputInstance,
  type StyleState,
} from 'react-native-enriched-markdown';

export default function App() {
  const ref = useRef<EnrichedMarkdownTextInputInstance>(null);
  const [state, setState] = useState<StyleState | null>(null);

  return (
    <View style={styles.container}>
      <EnrichedMarkdownTextInput
        ref={ref}
        placeholder="Type here..."
        onChangeState={setState}
        style={styles.input}
      />
      <View style={styles.toolbar}>
        <Button
          title={state?.bold.isActive ? 'Unbold' : 'Bold'}
          color={state?.bold.isActive ? 'green' : 'gray'}
          onPress={() => ref.current?.toggleBold()}
        />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, justifyContent: 'center', alignItems: 'center' },
  input: { width: '100%', fontSize: 20, padding: 10, maxHeight: 200, backgroundColor: 'lightgray' },
  toolbar: { flexDirection: 'row', gap: 8, marginTop: 8 },
});
```

Summary of what happens here:

1. Any methods imperatively called on the input to e.g. toggle some style must be used through a `ref` of `EnrichedMarkdownTextInputInstance` type. Here, `toggleBold` method that is called on the button press calls `ref.current?.toggleBold()`, which toggles the bold styling within the current selection.
2. All style state information is emitted by the `onChangeState` callback. The callback payload provides a nested object for each style (e.g., `bold`, `italic`), containing an `isActive` property to guide your UI logic — indicating if the style is currently applied (highlight the button).

## Inline Styles

Supported styles:

- bold
- italic
- underline
- strikethrough
- spoiler

Each of the styles can be toggled the same way as in the example from [usage section](#usage); call a proper `toggle` function on the component ref.

Each call toggles the style within the current text selection. They are being toggled on exactly the character range that is currently selected. When toggling the style with just the cursor in place (no selection), the style is ready to be used and will be applied to the next characters that the user inputs.

Styles are also available through the built-in native format bar that appears on text selection, and through the system context menu.

## Headings

Supported heading levels: H1–H6.

Headings are block-level: a heading applies to the whole paragraph the cursor (or selection) touches, unlike [inline styles](#inline-styles) which apply to a character range. Toggle a heading by calling `toggleHeading(level)` on the component ref with a level from `1` to `6`:

```tsx
<Button title="H1" onPress={() => ref.current?.toggleHeading(1)} />
```

Calling `toggleHeading` with the level already applied to the cursor's paragraph turns the heading back into a regular paragraph. The cursor's current heading level is reported through the [`onChangeState`](API_REFERENCE.md#onchangestate) payload as `heading: { isActive, level }` (`level` is `0` when the paragraph is not a heading), so you can highlight the active level in your toolbar.

Behavior notes:

- An emptied heading line stays a heading until you toggle it off, so characters you type next continue at the heading size.
- Pressing Enter at the end of a heading starts a regular paragraph on the next line (headings do not continue like list items).

Heading font sizes, weights, and colors are configurable per level — see [Customizing Styles](#customizing-enrichedmarkdowntextinput--styles).

## Lists

`EnrichedMarkdownTextInput` supports nested unordered (bullet) and ordered (numbered) lists, serialized to Markdown as `- ` / `1. ` with three spaces of indentation per nesting level. Ordered items are numbered by their position among adjacent same-depth siblings, so numbering stays correct as items are added, removed, or reordered. Like headings, list items are block-level — they apply to whole paragraphs. Manage them through the component ref:

- [`toggleUnorderedList()`](API_REFERENCE.md#toggleunorderedlist) — turns the cursor's paragraph(s) into bullet items, or back into regular paragraphs if they already are.
- [`toggleOrderedList()`](API_REFERENCE.md#toggleorderedlist) — same for numbered items; toggling one list type on the other replaces it.
- [`indentList()`](API_REFERENCE.md#indentlist) — nests the current item one level deeper. On a non-list paragraph it starts a bullet list.
- [`outdentList()`](API_REFERENCE.md#outdentlist) — lifts the current item out one level. Outdenting a top-level (depth 0) item removes the bullet.

On a hardware keyboard, **Tab** and **Shift+Tab** indent and outdent the current item.

Behavior notes:

- **Return continues the list** — pressing Return inside an item starts a new bullet at the same depth on the next line. Pressing Return on an empty item exits the list (the line becomes a regular paragraph).
- **Backspace at the start of an item** outdents it; at depth 0 it removes the bullet.
- An emptied list line stays a list item (its bullet keeps showing) until you toggle it off or Backspace out of it, so text you type next continues in the list.
- The bullet marker exists only in the serialized Markdown and the rendered glyph — it is never part of the editor's text, so it won't collide with `-`-prefixed text such as mentions.
- **List items are single-line.** Each item is exactly one paragraph. Importing or pasting Markdown with *loose* list items (an item containing multiple paragraphs) keeps only the item's first line as a list item — continuation paragraphs become regular paragraphs, not list-styled blocks. An indented line below an item is saved as part of that item.

Whether the cursor's paragraph is a list item, and its nesting depth, are reported through the [`onChangeState`](API_REFERENCE.md#onchangestate) payload as `unorderedList` / `orderedList` (`{ isActive, depth }`), so you can highlight the list buttons in your toolbar.

Use [`markdownStyle.list.itemSpacing`](API_REFERENCE.md#markdownstyle-1) to add vertical spacing between list items (bullet, numbered and task items alike) so they read as separate rows.

## Task Lists

Task items are saved as `- [ ] ` and `- [x] ` lines and drawn with a checkbox in place of the bullet. A task item is a list item: it nests with bullet and numbered items, and Tab, Return and Backspace work as they do for bullets. Manage them through the component ref:

- [`toggleTaskList()`](API_REFERENCE.md#toggletasklist) — turns the cursor's paragraph(s) into task items, or back into regular paragraphs if they already are. A bullet or numbered item becomes a task item at the same depth.
- [`toggleTaskListItemChecked()`](API_REFERENCE.md#toggletasklistitemchecked) — ticks or unticks the task items the selection touches. If the first one is not ticked, all of them are ticked; otherwise all are unticked.

Tapping a checkbox (clicking it on macOS and web) ticks or unticks its item. The caret does not move and the keyboard does not open. A tap on the item's text places the caret as usual. Checkboxes do nothing while `editable` is `false`.

Behavior notes:

- Return adds a new, unticked item. The item you were in keeps its tick.
- A numbered task item (`1. [ ] a`) loads as a task item and is saved as `- [ ] a`. Numbered items below it start again from 1.
- A tick is reported through [`onChangeMarkdown`](API_REFERENCE.md#onchangemarkdown). `onChangeText` does not fire, because the text stays the same, and `onChangeState` fires only for the item the cursor is in.
- Plain text, such as `onChangeText` and text pasted into other apps, has no checkbox, the same way it has no bullet.

Whether the cursor's paragraph is a task item, its depth and whether it is ticked are reported through the [`onChangeState`](API_REFERENCE.md#onchangestate) payload as `taskList` (`{ isActive, depth, checked }`).

Use [`markdownStyle.taskList`](API_REFERENCE.md#markdownstyle-1) to change the checkbox and how ticked items look.

## Quotes

Quote lines are saved as `> ` lines and drawn with a bar at their start. Like list items, a quote applies to whole paragraphs. Toggle it through the component ref:

- [`toggleBlockquote()`](API_REFERENCE.md#toggleblockquote) — turns the cursor's paragraph(s) into quote lines, or back into regular paragraphs if they already are. A heading or list item on those lines becomes a quote line.

Behavior notes:

- **Return continues the quote.** Pressing Return on an empty quote line ends the quote.
- **Backspace at the start of a quote line** ends the quote on that line.
- An emptied quote line stays in the quote (its bar keeps showing), so text you type next continues it.
- Quotes are one level deep. A nested quote loads as one quote, and a heading or list item inside a quote keeps its heading or list and loses the quote.

Whether the cursor's paragraph is a quote line is reported through the [`onChangeState`](API_REFERENCE.md#onchangestate) payload as `blockquote` (`{ isActive }`).

Use [`markdownStyle.blockquote`](API_REFERENCE.md#markdownstyle-1) to change the bar, the gap before the text and the text color.

## Admonitions

Admonitions are GitHub alerts: a quote that starts with a `> [!NOTE]`, `> [!TIP]`, `> [!IMPORTANT]`, `> [!WARNING]` or `> [!CAUTION]` line. The input draws them with a bar in the type's color and a header with an icon and a title. The header is not text, so the cursor does not enter it. Like a quote, an admonition applies to whole paragraphs, and lines of the same type next to each other form one admonition. Toggle it through the component ref:

- [`toggleAdmonition(type)`](API_REFERENCE.md#toggleadmonitiontype-admonitiontype) — turns the cursor's paragraph(s) into an admonition of that type, or back into regular paragraphs if they already are one of that type. Use it with another type to change the type. A heading, list item or quote line on those lines becomes an admonition line.

```tsx
<Button title="Note" onPress={() => ref.current?.toggleAdmonition('note')} />
<Button title="Warning" onPress={() => ref.current?.toggleAdmonition('warning')} />
```

Behavior notes:

- **Return continues the admonition.** Pressing Return on an empty admonition line ends it.
- **Backspace at the start of an admonition line** ends the admonition on that line.
- Two admonitions of different types next to each other are saved with a blank line between them. So are an admonition and a quote.
- Typing `[!NOTE]` in a quote does not start an admonition. The text is saved escaped (`> \[!NOTE\]`) and stays text. Use `toggleAdmonition` or the [markdown shortcut](#markdown-shortcuts).
- Admonitions are one level deep, like quotes. A heading, list item, code block or table inside an admonition keeps its own block and loses the admonition.

Whether the cursor's paragraph is an admonition line, and its type, are reported through the [`onChangeState`](API_REFERENCE.md#onchangestate) payload as `admonition` (`{ isActive, type }`). `blockquote.isActive` is `false` in an admonition.

Use [`markdownStyle.blockquote.admonitions`](API_REFERENCE.md#markdownstyle-1) to change the color and background of each type, and [`admonitionTitles`](API_REFERENCE.md#admonitiontitles-1) to rename or translate the titles.

## Code Blocks

Code blocks are saved as fenced blocks (```` ``` ````) and drawn in a box with a monospaced font. Like a quote, a code block applies to whole paragraphs, and code lines next to each other form one block. Toggle it through the component ref:

- [`toggleCodeBlock()`](API_REFERENCE.md#togglecodeblock) — turns the cursor's paragraph(s) into code lines, or back into regular paragraphs if they already are. A heading, list item or quote line on those lines becomes a code line.
- [`setCodeBlockLanguage(language)`](API_REFERENCE.md#setcodeblocklanguagelanguage-string) — sets the language of every code block the selection touches. Pass `''` to remove it.

```tsx
<EnrichedMarkdownTextInput ref={ref} onChangeState={setState} />

<LanguagePicker
  visible={state.codeBlock.isActive}
  value={state.codeBlock.language}
  onSelect={(language) => ref.current?.setCodeBlockLanguage(language)}
/>
```

Code with a language is colored as you type, in the same colors and for the same languages as in `EnrichedMarkdownText`. See [Code-block syntax highlighting](CODE_HIGHLIGHT.md) for the list of languages and how to add one. Code stays in one color when the language is missing or unknown, when the code is longer than about 50 KB or 2,000 lines, or when highlighting is turned off in your build.

Behavior notes:

- **Return continues the code block.** Pressing Return on an empty last line ends the block.
- **Backspace at the start of the first line** turns that line back into a regular paragraph.
- Code is plain text. Bold, italic, links and the other inline styles are removed from lines that become code, and the style commands do nothing there. Characters such as `*` and `#` are saved as typed.
- **Pasting into a code block** inserts the text as it is. It is not read as markdown.
- On iOS and Android the keyboard does not capitalize or autocorrect code lines. On iOS it also keeps quotes and dashes as typed.
- The language after the opening fence (```` ```swift ````) is kept when markdown is loaded and saved. Any text after the language is dropped, and so is a language longer than 256 bytes.
- A code block inside a quote or list item loads as a code block and loses the quote or list.
- A code block has one language. When two blocks become one, it keeps the language of the first line that has one.
- Two code blocks in a row load with an empty line between them, so they stay two blocks.
- An image in a code line is saved as its markdown text.

Whether the cursor's paragraph is a code line is reported through the [`onChangeState`](API_REFERENCE.md#onchangestate) payload as `codeBlock` (`{ isActive, language }`). `language` is `""` when the block has none.

Use [`markdownStyle.codeBlock`](API_REFERENCE.md#markdownstyle-1) to change the colors, the border, the padding, the font and the syntax colors.

## Tables

Tables are saved as GFM tables and drawn as a grid. Each row is one line of the input, and the first row is the header. Manage them through the component ref:

- [`insertTable(rows?, columns?)`](API_REFERENCE.md#inserttablerows-number-columns-number) — inserts an empty table, 2 by 2 unless you pass a size, and puts the cursor in its first cell.
- [`insertTableRow()`](API_REFERENCE.md#inserttablerow) — adds an empty row below the cursor's row.
- [`insertTableColumn()`](API_REFERENCE.md#inserttablecolumn) — adds an empty column to the right of the cursor's column.
- [`removeTableRow()`](API_REFERENCE.md#removetablerow), [`removeTableColumn()`](API_REFERENCE.md#removetablecolumn) — remove the cursor's row or column. Removing the only one removes the table.
- [`setTableColumnAlignment(alignment)`](API_REFERENCE.md#settablecolumnalignmentalignment-tablecolumnalignment) — aligns the cursor's column: `'left'`, `'center'`, `'right'` or `'none'`.

Behavior notes:

- **Return and Tab move to the next cell.** In the last cell they add a row. Pressing Return on an empty last row ends the table. Shift+Tab moves to the previous cell.
- **Backspace at the start of a cell** moves to the previous cell and deletes nothing. In the first cell of a row with no text it removes the row.
- A cell holds one line of text. Line breaks and tabs that are typed or pasted into a cell become spaces.
- Bold, italic, links and the other inline styles work in cells. Headings, lists, quotes and code blocks do not: those commands and the [markdown shortcuts](#markdown-shortcuts) leave table rows alone. Markdown pasted into a cell keeps its inline styles and loses its blocks.
- Deleting a selection inside one row empties the selected cells and keeps them. In a selection over several lines, rows that are selected from start to end are removed, and a row that is only partly selected keeps its other cells.
- Text typed over several cells goes into the first one. Text typed over a whole table replaces the table.
- Copying part of a row copies its text. Copying whole rows copies a table.
- A table pasted into a line of text gets its own lines.
- A row with fewer cells than the table has columns is saved with empty cells at its end.
- **A table wider than the input** does not scroll. On iOS, Android and macOS its rows wrap like text, with a line between cells in place of the column grid. On web the text wraps inside the cells, and words break when they would not fit otherwise. With many columns (about nine at phone width) the table still sticks out of the editor.
- A table inside a quote or list item loads as a table and loses the quote or list. A table that starts on a checkbox item's line stays text, so the checkbox is kept.
- Two tables always have an empty line between them. Backspace on that line moves to the end of the table above, and Delete does nothing.
- In the text from `onChangeText`, the cells of a row are separated by a tab character.

Whether the cursor is in a table, and in which cell, is reported through the [`onChangeState`](API_REFERENCE.md#onchangestate) payload as `table` (`{ isActive, row, column, alignment }`). `row` and `column` start at `0`, and row `0` is the header.

Use [`markdownStyle.table`](API_REFERENCE.md#markdownstyle-1) to change the borders, the header and the cell padding.

## Links

Links are a piece of text with a URL attributed to it. They can be managed by calling methods on the input ref:

- [`setLink(url)`](API_REFERENCE.md#setlinkurl-string) — applies a link to the currently selected text.
- [`insertLink(text, url)`](API_REFERENCE.md#insertlinktext-string-url-string) — inserts a new link at the cursor position with the given text and URL. Useful when there is no selection.
- [`removeLink()`](API_REFERENCE.md#removelink) — removes the link from the current selection.

The built-in native format bar also includes a link option that presents a URL prompt when text is selected.

A complete example of a setup that supports both setting links on the selected text, as well as inserting them at the cursor position can be found in the example app code.

## Images

An image is one character in the input. It is drawn inline at a fixed size and saved as `![alt](url)`.

- [`insertImage(url, alt?)`](API_REFERENCE.md#insertimageurl-string-alt-string) — inserts an image at the cursor position, replacing the selection if there is one.

Images in the Markdown passed to `defaultValue`, `setValue()` and `insertText()` load the same way. The cursor moves over an image in one step, and Backspace removes it.

Each image fits inside a square box. Use [`markdownStyle.inlineImage.size`](API_REFERENCE.md#markdownstyle-1) to change the size of the box.

In the text from `onChangeText`, an image is the object replacement character (`U+FFFC`). Copying as plain text writes the alt text in its place.

An image title is not kept: `![alt](url "title")` is saved as `![alt](url)`.

## Auto-Link Detection

`EnrichedMarkdownTextInput` can automatically detect URLs as the user types and convert them into Markdown links. Detected links are visually styled in the input and serialized as `[text](url)` in the Markdown output.

### Basic usage

Auto-link detection is enabled by default. URLs like `google.com`, `www.google.com`, and `https://google.com` are detected when followed by a space or newline.

Bare domains and `www.` prefixes are automatically normalized with `https://` (e.g., `google.com` becomes `[google.com](https://google.com)`).

### Custom regex

You can provide a custom regex pattern to control which text is detected as a link:

```tsx
<EnrichedMarkdownTextInput
  linkRegex={/https?:\/\/[^\s]+/i}
/>
```

Pass `null` to disable auto-link detection entirely:

```tsx
<EnrichedMarkdownTextInput linkRegex={null} />
```

### Listening for detections

Use the `onLinkDetected` callback to be notified when a new link is detected:

```tsx
<EnrichedMarkdownTextInput
  onLinkDetected={({ text, url, start, end }) => {
    console.log(`Detected link: ${text} -> ${url} at [${start}, ${end}]`);
  }}
/>
```

The callback fires only for newly detected links — not for links that were already detected and remain unchanged.

### Interaction with manual links

When a manual link is applied (via `setLink` or `insertLink`) over an auto-detected link, the auto-detected link is replaced by the manual one. Auto-link detection skips ranges that already contain a manual link.

## Markdown Shortcuts

On iOS, macOS and Android, with `markdownShortcuts` enabled, typing a markdown block prefix at the start of a paragraph and following it with a space converts the paragraph into that block and removes the prefix — the convention Notion, Bear, Obsidian and Apple Notes users expect:

| Typed | Becomes |
|---|---|
| `# ` … `###### ` | Heading 1 … 6 |
| `- `, `* `, `+ ` | Bullet list item |
| `1. `, `1) ` (any number) | Numbered list item |
| `> ` | Quote |
| `[!NOTE] `, `[!TIP] `, `[!IMPORTANT] `, `[!WARNING] `, `[!CAUTION] ` at the start of a quote line, in any letter case | Admonition of that type |
| ```` ``` ```` + space | Code block |
| ```` ```js ```` + space (any language) | Code block in that language |
| `[ ] `, `[] `, `[x] `, `[X] `, alone or after `- `, `* ` or `+ ` | Task list item, ticked for `[x]` and `[X]` |

```tsx
<EnrichedMarkdownTextInput markdownShortcuts />
```

It is **off by default**: an app that treats `#` or `-` as literal text (tags, channel names, dashes) sees no change unless it opts in. Pass a config object to enable a subset — an omitted key is off:

```tsx
<EnrichedMarkdownTextInput markdownShortcuts={{ heading: true }} />
```

Behavior notes:

- The shortcut only fires on a **plain paragraph**. Typing `# ` inside an existing heading or list item leaves the text alone. There are two exceptions. A task prefix (`[ ] `, `[] `, `[x] ` or `[X] `) at the start of a bullet or numbered item turns it into a task item at the same depth. An admonition marker (`[!NOTE] ` and the other four) at the start of a quote line turns that line into an admonition, so typing `> [!NOTE] ` gives one.
- It is a **typing** affordance: it converts only text that was inserted, so pasting `# Title`, typing over a selection or committing an autocorrection never reformats a line. Markdown that is loaded into the input is parsed as markdown already.
- The conversion goes through the same block pipeline as [`toggleHeading`](#headings) and the [list commands](#lists), so `onChangeState`, serialization and Return-continues-the-list behave exactly as if the block had been toggled from a toolbar.
- Backspace at the start of a freshly converted **list item** removes the marker again (the existing list Backspace rule). A converted heading is turned off with `toggleHeading` or by deleting the line.
- Without the shortcut a literal `# Heading` paragraph still serializes as `# Heading`, so it would become a heading the next time the markdown is loaded. Enabling shortcuts makes what the user sees while typing agree with what they get after a reload.

## Caret Position Tracking

`EnrichedMarkdownTextInput` can report the caret's pixel position relative to the input, which is useful when the input is embedded in a scrollable container with `scrollEnabled={false}` and you need to keep the caret visible.

### `onCaretRectChange`

A push-based callback that fires whenever the caret moves (typing, selection change, content reflow). The native side diffs the caret rect before emitting, so redundant events are suppressed automatically.

```tsx
<EnrichedMarkdownTextInput
  scrollEnabled={false}
  onCaretRectChange={(rect) => {
    console.log(rect);
  }}
/>
```

### `getCaretRect()`

An imperative, pull-based method for one-off queries. Returns a Promise that resolves with the current caret rect.

```tsx
const rect = await ref.current?.getCaretRect();
```

## Mentions

`EnrichedMarkdownTextInput` supports mention flows with configurable trigger indicators, lifecycle events for showing suggestion lists, and per-pattern styling via `linkVariants`.

See [Mentions](MENTIONS.md) for full documentation on setup, events, ref methods, and styling.

## Clipboard

The input's content can be copied to the system clipboard from a ref, without requiring the user to select text and open the context menu:

- [`copyToClipboard()`](API_REFERENCE.md#copytoclipboard) — copies the full content to the system clipboard, matching the result of selecting all text and pressing the context menu's copy action. The selection is left unchanged, and calling it on an empty input is a no-op.

On iOS, macOS and Android the clipboard receives both plain text and the Markdown source (a private pasteboard type on Apple platforms, a vendor MIME type on Android), so pasting back into an `EnrichedMarkdownTextInput` restores the formatting; external apps receive plain text only.

## Undo and Redo

On web the input keeps its own undo history, and the ref's [`undo()`](API_REFERENCE.md#undo) and [`redo()`](API_REFERENCE.md#redo) step through it. [`onChangeHistoryState`](API_REFERENCE.md#onchangehistorystate) reports whether either has a step to take, so toolbar buttons can be disabled:

```tsx
const [history, setHistory] = useState({ canUndo: false, canRedo: false });

<EnrichedMarkdownTextInput ref={ref} onChangeHistoryState={setHistory} />
<Button title="Undo" disabled={!history.canUndo} onPress={() => ref.current?.undo()} />
<Button title="Redo" disabled={!history.canRedo} onPress={() => ref.current?.redo()} />
```

Both methods and the event are web-only for now: on iOS and Android the methods do nothing and the event never fires. See [Web Editor](WEB_INPUT.md#undo-and-redo) for how the history behaves on web.

## Style Detection

All of the above styles can be detected with the use of [onChangeState](API_REFERENCE.md#onchangestate) callback payload.

You can find some examples in the [usage section](#usage) or in the example app.

## Other Events

`EnrichedMarkdownTextInput` emits a few more events that may be of use:

- [onFocus](API_REFERENCE.md#onfocus-1) - emits whenever input focuses.
- [onBlur](API_REFERENCE.md#onblur) - emits whenever input blurs.
- [onChangeText](API_REFERENCE.md#onchangetext) - returns the input's plain text (without Markdown syntax) anytime it changes.
- [onChangeMarkdown](API_REFERENCE.md#onchangemarkdown) - returns the Markdown string parsed from current input text and styles anytime it would change. As parsing the Markdown on each input change can be expensive, not assigning the event's callback will skip the serialization for better performance.
- [onChangeSelection](API_REFERENCE.md#onchangeselection) - returns `{ start, end }` of the current selection, useful for working with [links](#links).
- [onKeyPress](API_REFERENCE.md#onkeypress) - returns `{ nativeEvent: { key } }` for every keystroke before it is applied to the content, mirroring React Native TextInput's `onKeyPress`.

## Keyboard Dismissal

`EnrichedMarkdownTextInput` registers with React Native's text-input focus tracking (`TextInput.State`), so scroll containers treat it exactly like the built-in `TextInput`. No props on the input are involved — the behavior is controlled by the surrounding `ScrollView` / `FlatList`:

- With the soft keyboard open, tapping outside the focused input blurs it and dismisses the keyboard, following the scroll container's [`keyboardShouldPersistTaps`](https://reactnative.dev/docs/scrollview#keyboardshouldpersisttaps) setting. In the default `'never'` mode the dismissing tap is consumed (the classic first-tap-dismisses, second-tap-presses behavior); `'handled'` dismisses only on taps no child handles; `'always'` never auto-dismisses.
- Scrolling does not dismiss the keyboard unless the container sets [`keyboardDismissMode`](https://reactnative.dev/docs/scrollview#keyboarddismissmode).
- [`Keyboard.dismiss()`](https://reactnative.dev/docs/keyboard#dismiss) blurs the input when it is the focused field.

Matching `TextInput`, none of this applies while a hardware keyboard is in use (for example the iOS Simulator with **Connect Hardware Keyboard** enabled): with no soft keyboard on screen there is nothing to dismiss, so outside taps intentionally leave the input focused.

## RTL Support

`EnrichedMarkdownTextInput` resolves writing direction **per paragraph**, matching the read-only [`EnrichedMarkdownText`](RTL.md) renderer. Arabic, Hebrew, and Persian content right-aligns automatically as the user types — even mixed with English paragraphs in the same input.

### Platform setup

No setup is required. Both platforms autodetect direction per paragraph out of the box.

- **Android** — `EditText` resolves direction per paragraph via `View.TEXT_DIRECTION_FIRST_STRONG` (the platform default). The [`writingDirection`](#writingdirection-prop-ios) prop is accepted but has no effect.
- **iOS** — TextKit's `NSWritingDirectionNatural` follows the app's global UI layout direction and does not do per-paragraph first-strong. The library applies first-strong itself after every formatting pass. The mode is controlled by [`writingDirection`](#writingdirection-prop-ios) and defaults to `'first-strong'`.
- **Web** — each line with a letter gets `dir="auto"`, so the browser resolves it from its first strong character; a line with none inherits the input's direction. List indent and markers use CSS logical properties, so they flip on RTL lines.

### `writingDirection` prop (iOS)

| Value | Behavior |
|---|---|
| `'first-strong'` (default) | Per-paragraph autodetection. Neutral-only paragraphs fall back to the view's resolved layout direction. Matches Android. |
| `'auto'` | React Native parity. TextKit follows the app's `userInterfaceLayoutDirection`; mixed-direction documents do not auto-resolve. |
| `'ltr'` | Forces LTR on every paragraph. |
| `'rtl'` | Forces RTL on every paragraph. |

```tsx
<EnrichedMarkdownTextInput writingDirection="rtl" placeholder="اكتب هنا..." />
```

### Known limitations

- **Placeholder** follows the host view's layout direction, not the prop. If you need an RTL placeholder, wrap the input in `<View style={{ direction: 'rtl' }}>` or set `I18nManager.forceRTL(true)`.
- **Mixed paragraphs while typing** — newly inserted characters in an empty paragraph briefly inherit the previous paragraph's direction; the first-strong pass corrects this on the next input event.

See [RTL Support](RTL.md) for the full per-element behavior on the rendered output side.

## Customizing \<EnrichedMarkdownTextInput /> Styles

`EnrichedMarkdownTextInput` accepts a `markdownStyle` prop for customizing how formatted text appears in the input:

```tsx
<EnrichedMarkdownTextInput
  markdownStyle={{
    strong: { color: '#1D4ED8' },
    em: { color: '#7C3AED' },
    link: { color: '#2563EB', underline: true },
    h1: { fontSize: 28, fontWeight: 'bold', color: '#111827' },
  }}
/>
```

Available style properties:

- `strong.color` — text color for bold text (defaults to the input's text color).
- `em.color` — text color for italic text (defaults to the input's text color).
- `link.color` — text color for links (defaults to `#2563EB`).
- `link.underline` — whether links are underlined (defaults to `true`).
- `link.backgroundColor` — background behind link text (defaults to `transparent`).
- `linkVariants` — per-URL link styling; see [Link Variants](MENTIONS.md#link-variants-styling).
- `spoiler.color` — text color for spoiler text (defaults to `#374151`).
- `spoiler.backgroundColor` — background color for spoiler text (defaults to `#E5E7EB`).
- `h1`–`h6` — per-level heading styling, each accepting `fontSize`, `fontWeight`, and `color`. Defaults match the read-only `EnrichedMarkdownText` renderer (sizes `30/24/20/18/16/14`, bold) so headings look the same in the editor and a rendered preview. Omitted levels (or fields) fall back to those defaults.
- `list.itemSpacing` — vertical spacing (points) added above each bullet, numbered and task item (defaults to `0`).
- `blockquote.borderColor`, `blockquote.borderWidth` — the bar at the start of quote lines (defaults to `#D1D5DB` and `3`).
- `blockquote.gapWidth` — space between the bar and the text (defaults to `16`).
- `blockquote.color` — text color in quotes (defaults to `#4B5563`). Text that has its own color, like a link, keeps it.
- `blockquote.admonitions` — colors of admonitions, keyed by type (`note`, `tip`, `important`, `warning`, `caution`). Each type accepts `color` (the bar, the icon and the title; defaults to GitHub's alert colors) and `backgroundColor` (defaults to `transparent`). Admonitions keep the quote's `borderWidth`, `gapWidth` and text `color`.
- `inlineImage.size` — width and height of the box an image is drawn in (defaults to `20`).
- `codeBlock.color`, `codeBlock.backgroundColor` — text and background color of code blocks (defaults to `#F3F4F6` and `#1F2937`).
- `codeBlock.borderColor`, `codeBlock.borderWidth`, `codeBlock.borderRadius` — the border of the box (defaults to `#374151`, `1` and `8`).
- `codeBlock.padding` — space between the box and the code (defaults to `16`).
- `codeBlock.fontFamily`, `codeBlock.fontSize` — the font of the code (defaults to the platform's monospaced font and `14`).
- `codeBlock.syntaxColors` — colors of the syntax tokens, with the same [14 keys and defaults](CODE_HIGHLIGHT.md#usage) as in `EnrichedMarkdownText`.
- `taskList.checkedColor` — fill of a ticked checkbox (defaults to `#2196F3` on Android and `#007AFF` elsewhere).
- `taskList.borderColor` — border of an unticked checkbox (defaults to `#9E9E9E`).
- `taskList.checkmarkColor` — color of the checkmark (defaults to `#FFFFFF`).
- `taskList.checkboxSize`, `taskList.checkboxBorderRadius` — size and corner radius of the checkbox (defaults to 90% of the font size and `3`).
- `taskList.checkedTextColor` — text color of ticked items (defaults to the input's text color). Text that has its own color, like a link, keeps it.
- `taskList.checkedStrikethrough` — draws a line through the text of ticked items (defaults to `false`).
- `table.borderColor`, `table.borderWidth` — the lines between and around cells (defaults to `#E5E7EB` and `1`).
- `table.headerBackgroundColor` — background of the header row (defaults to `#9CA3AF1F`, a light gray tint that works on light and dark backgrounds).
- `table.headerTextColor` — text color of the header row (defaults to the input's text color). Text that has its own color, like a link, keeps it.
- `table.cellPaddingHorizontal`, `table.cellPaddingVertical` — space between a cell's border and its text (defaults to `12` and `8`).
