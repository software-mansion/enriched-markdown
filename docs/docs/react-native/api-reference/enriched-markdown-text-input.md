---
sidebar_label: EnrichedMarkdownTextInput
sidebar_position: 2
---

import InteractiveExample from '@site/src/components/InteractiveExample';
import LivePreview from '@site/src/components/LivePreview';
import Link from '@docusaurus/Link';
import FirstEditorSrc from '!!raw-loader!@site/src/examples/react-native/basics/your-first-project/FirstEditor';

import DefaultValueSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/DefaultValue';
import PlaceholderSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/Placeholder';
import PlaceholderTextColorSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/PlaceholderTextColor';
import EditableSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/Editable';
import AutoFocusSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/AutoFocus';
import ScrollEnabledSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/ScrollEnabled';
import MultilineSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/Multiline';
import MarkdownShortcutsSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/MarkdownShortcuts';
import AutoCapitalizeSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/AutoCapitalize';
import CursorColorSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/CursorColor';
import SelectionColorSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/SelectionColor';
import StyleSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/Style';
import MarkdownStyleSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/MarkdownStyle';
import LinkRegexSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/LinkRegex';
import MentionsSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/Mentions';
import ContextMenuItemsSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/ContextMenuItems';
import SelectionMenuConfigSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/SelectionMenuConfig';
import FormatMenuConfigSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/FormatMenuConfig';
import WritingDirectionSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/WritingDirection';
import OnChangeTextSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/OnChangeText';
import OnChangeMarkdownSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/OnChangeMarkdown';
import OnChangeSelectionSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/OnChangeSelection';
import OnChangeStateSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/OnChangeState';
import OnKeyPressSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/OnKeyPress';
import OnCaretRectChangeSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/OnCaretRectChange';
import OnLinkDetectedSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/OnLinkDetected';
import FocusBlurSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/FocusBlur';
import PressSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/Press';
import SetValueSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/SetValue';
import GetMarkdownSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/GetMarkdown';
import InsertTextSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/InsertText';
import CopyToClipboardSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/CopyToClipboard';
import SetSelectionSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/SetSelection';
import CaretSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/Caret';
import ToggleBoldSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/ToggleBold';
import ToggleItalicSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/ToggleItalic';
import ToggleUnderlineSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/ToggleUnderline';
import ToggleStrikethroughSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/ToggleStrikethrough';
import ToggleSpoilerSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/ToggleSpoiler';
import ToggleHeadingSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/ToggleHeading';
import ToggleUnorderedListSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/ToggleUnorderedList';
import ToggleOrderedListSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/ToggleOrderedList';
import ToggleBlockquoteSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/ToggleBlockquote';
import ToggleAdmonitionSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/ToggleAdmonition';
import SetCodeBlockLanguageSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/SetCodeBlockLanguage';
import ToggleCodeBlockSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/ToggleCodeBlock';
import ToggleTaskListSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/ToggleTaskList';
import IndentOutdentSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/IndentOutdent';
import SetLinkSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/SetLink';
import InsertLinkSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/InsertLink';
import RemoveLinkSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/RemoveLink';
import InsertImageSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/InsertImage';
import InsertTableSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/InsertTable';
import StartMentionSrc from '!!raw-loader!@site/src/examples/react-native/api-reference/enriched-markdown-text-input/StartMention';

# EnrichedMarkdownTextInput

export const nativeOnly = (
<>iOS and Android only for now - the <Link to="/react-native/guides/web-editor">web editor</Link> does not support this yet, so the code is shown for reference.</>
);

export const focusOnLoad = (
<>Runs on web, but a live preview would steal focus and scroll this page on load - the code is shown for reference.</>
);

`EnrichedMarkdownTextInput` is a native, [WYSIWYG](https://en.wikipedia.org/wiki/WYSIWYG) rich text editor whose content is Markdown: the user sees formatted text as they type - bold looks bold, not `**bold**` - while the value is stored as Markdown. Seed it with a Markdown string and read the edited content back as Markdown whenever you need it. Markdown is the source of truth on both sides of the edit, so content round-trips cleanly in and out. It renders with the platform's native text stack (`UITextView` on iOS, `EditText` on Android), and is an **uncontrolled** input - it does not hold its value in React state or props, but talks directly to the underlying native component, which keeps it fast and simple.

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
      <Button
        title={state?.bold.isActive ? 'Unbold' : 'Bold'}
        color={state?.bold.isActive ? 'green' : 'gray'}
        onPress={() => ref.current?.toggleBold()}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  container: { gap: 8 },
  input: {
    fontSize: 18,
    padding: 12,
    minHeight: 96,
    backgroundColor: '#eef0ff',
  },
});
```

The example above shows the two patterns you will use everywhere:

- **Drive formatting through the ref.** Call methods like [`toggleBold()`](#togglebold) to apply a style to the current selection or cursor.
- **Read active styles from [`onChangeState`](#onchangestate).** It reports which styles are active at the cursor, so your toolbar can highlight the right buttons.

## Props

`EnrichedMarkdownTextInput` accepts every prop below. It also forwards the standard React Native [`View`](https://reactnative.dev/docs/view#props) props - such as `testID`, `onLayout`, `pointerEvents`, and the `accessibility*` props - to the underlying native view.

:::note
Props marked with a <IosBadge />, <AndroidBadge /> or <WebBadge /> badge only take effect on that platform - they are flagged with a matching colored dot in the table of contents. The input also runs on web as an editor that supports a subset of this page - see [Web editor](/react-native/guides/web-editor) for which props and methods apply there. Examples for what the web editor supports run live below; the rest show their source.
:::

Every shape printed inline below is an exported type you can import from the package root: `MarkdownTextInputStyle`, `StyleState`, `HeadingLevel`, `ContextMenuItem`, `InputSelectionMenuConfig`, `FormatMenuConfig`, `MarkdownShortcutsConfig`, `CaretRect`, and the event payloads. Note that the unprefixed `ContextMenuItem` is **this** component's type; the renderer's equivalent is exported as `TextContextMenuItem`.

### `defaultValue`

Initial Markdown content. It is parsed and formatting is applied on mount.

<PropInfo type="string" />

:::important
Following React Native `TextInput` semantics, `defaultValue` is read **once, at mount** - later changes to it are ignored. To replace the content imperatively afterwards, call [`setValue`](#setvaluemarkdown-string) on the ref.
:::

<LivePreview src={DefaultValueSrc} />

### `placeholder`

Text shown while the input is empty.

<PropInfo type="string" />

:::important
The placeholder is plain text, not Markdown. Unlike [`defaultValue`](#defaultvalue), Markdown syntax here is shown literally - `**bold**` appears as those raw characters, never as bold text. It is drawn as a plain label, so it also ignores [`markdownStyle`](#markdownstyle); use [`placeholderTextColor`](#placeholdertextcolor) and the base `style` font to style it.
:::

<LivePreview src={PlaceholderSrc} />

### `placeholderTextColor`

Color of the placeholder text.

<PropInfo type="ColorValue" typeHref="https://reactnative.dev/docs/colors" />

<LivePreview src={PlaceholderTextColorSrc} />

### `editable`

Whether the input can be edited. On iOS and macOS, `false` leaves the content selectable but unchangeable. On Android it maps to the view's enabled state, which disables the whole text field - no touch, no selection, no focus.

<PropInfo type="boolean" default="true" />

<LivePreview src={EditableSrc} />

### `autoFocus`

Whether the input focuses itself on mount.

<PropInfo type="boolean" default="false" />

<LivePreview src={AutoFocusSrc} unavailable unavailableLabel="Preview disabled" unavailableReason={focusOnLoad} />

### `scrollEnabled`

Whether the input scrolls its own content when it overflows. Set to `false` when the input lives inside an outer `ScrollView` and you size it to its content; pair it with [`onCaretRectChange`](#oncaretrectchange) to keep the caret visible.

<PropInfo type="boolean" default="true" />

<LivePreview src={ScrollEnabledSrc} unavailable unavailableReason={nativeOnly} />

### `multiline`

Whether the input accepts multiple lines.

<PropInfo type="boolean" default="true" />

<LivePreview src={MultilineSrc} unavailable unavailableReason={nativeOnly} />

### `markdownShortcuts`

Converts Markdown block prefixes typed at the start of a paragraph into real blocks, the way Notion, Bear and Obsidian do. Typing `## ` turns the line into a heading, `- ` into a bullet item, `1. ` into a numbered item, `> ` into a quote, ```` ``` ```` and a space into a code block (```` ```js ```` and a space also sets its language), `[ ] `, `[] `, `[x] ` or `[X] ` into a task item - and the prefix plus its space is removed from the text. The task prefixes also work after `- `, and at the start of a bullet or numbered item. In a quote line, `[!NOTE] ` or one of the other four markers at the start turns the line into an [admonition](#toggleadmonition), so typing `> [!NOTE] ` gives one.

`true` enables all seven. Pass a `MarkdownShortcutsConfig` to enable a subset; an omitted key is **off**, so `{ heading: true }` enables headings and nothing else.

<PropInfo type="boolean | MarkdownShortcutsConfig" default="false" />

```ts
interface MarkdownShortcutsConfig {
  heading?: boolean; // `#` through `######` + space
  unorderedList?: boolean; // `-`, `*` or `+` + space
  orderedList?: boolean; // `1.` or `1)` + space
  blockquote?: boolean; // `>` + space
  codeBlock?: boolean; // ``` or ```js + space
  taskList?: boolean; // `[ ]`, `[]`, `[x]` or `[X]` + space
  admonition?: boolean; // `[!NOTE]` + space in a quote line
}
```

:::note
It is off by default because it is a user-visible behavior change: an app where `#` starts a tag, or `-` is just a dash, would otherwise see those characters disappear as the user types.
:::

<LivePreview src={MarkdownShortcutsSrc} unavailable unavailableReason={nativeOnly} />

### `autoCapitalize`

Auto-capitalization behavior, mirroring the [prop of the same name](https://reactnative.dev/docs/textinput#autocapitalize) on React Native's `TextInput`.

<PropInfo type="'none' | 'sentences' | 'words' | 'characters'" default="'sentences'" />

:::note
The prop is typed as `string` so that future platform values do not break the type. Only the four values above are recognized; anything else silently falls back to `'none'` on Android.
:::

<LivePreview src={AutoCapitalizeSrc} unavailable unavailableReason={nativeOnly} />

### `cursorColor`

Color of the text caret.

<PropInfo type="ColorValue" typeHref="https://reactnative.dev/docs/colors" />

:::caution
On **Android** and **macOS**, `cursorColor` (the caret) and [`selectionColor`](#selectioncolor) (the selection highlight) are independent - set them to whatever two colors you like.

On **iOS** there is no separate caret color: both props map to the text view's single `tintColor`, which UIKit uses for the caret, selection, and handles together. If you set them to two different colors, **`selectionColor` wins** (it is applied last) - the caret, selection, and handles all take the `selectionColor`, and `cursorColor` has no visible effect. So on iOS, style the caret through `selectionColor` and leave `cursorColor` unset.
:::

<LivePreview src={CursorColorSrc} />

### `selectionColor`

Color of the text selection highlight. On Android and macOS it affects only the selection background. On Android, use [`selectionHandleColor`](#selectionhandlecolor) to color the handles. On iOS it shares a single tint with the caret and selection handles, so it also sets the caret color and takes precedence over [`cursorColor`](#cursorcolor).

<PropInfo type="ColorValue" typeHref="https://reactnative.dev/docs/colors" />

<LivePreview src={SelectionColorSrc} />

### `selectionHandleColor` <AndroidBadge /> {#selectionhandlecolor}

Color of the selection handles: the drag anchors at both ends of a selection and the single handle under the caret. No-op on Android API levels below 29. On iOS the handles share a single tint with the caret and selection highlight, so set [`selectionColor`](#selectioncolor) there.

<PropInfo type="ColorValue" typeHref="https://reactnative.dev/docs/colors" />

### `style`

Style for the input view. Accepts both [`ViewStyle`](https://reactnative.dev/docs/view-style-props) layout properties (`padding`, `margin`, `backgroundColor`, the [flexbox](https://reactnative.dev/docs/flexbox) props) and [`TextStyle`](https://reactnative.dev/docs/text-style-props) properties (`fontSize`, `color`, `fontFamily`, `lineHeight`), which set the base text appearance the Markdown styles build on.

<PropInfo type="ViewStyle | TextStyle" />

:::note
The input uses the regular `style` prop directly, just like a native `TextInput`: here `TextStyle` values (`fontSize`, `color`, ...) really do set the base text appearance, so the name is honest. The read-only [`EnrichedMarkdownText`](/react-native/api-reference/enriched-markdown-text) renames its equivalent to `containerStyle` instead, because there `style` would only affect the wrapper box, not the rendered text. To restyle the formatted elements (bold, links, headings, ...), use [`markdownStyle`](#markdownstyle).
:::

<LivePreview src={StyleSrc} />

### `markdownStyle`

Overrides for how formatted text is painted inside the input. Its type, `MarkdownTextInputStyle`, is a subset of the renderer's `MarkdownStyle` - the editor styles inline formatting, links, spoilers, headings, list item spacing, task list checkboxes, quotes, admonitions, code blocks, tables, and the size of images. Every field is optional. The defaults match the read-only [`EnrichedMarkdownText`](/react-native/api-reference/enriched-markdown-text) renderer, so content looks the same in the editor and a rendered preview. Task lists differ in one way: ticked text keeps the input's text color, while the renderer draws it black. See [Editor styles](/react-native/api-reference/style-properties#editor-styles) for the full list of styleable properties.

<PropInfo type="MarkdownTextInputStyle" default="{}" />

On web, the [web editor](/react-native/guides/web-editor#styling) honors every key except `linkVariants`.

<LivePreview src={MarkdownStyleSrc} />

### `admonitionTitles`

Header titles of [admonitions](#toggleadmonition) in the input, keyed by type. It works like [`admonitionTitles`](/react-native/api-reference/enriched-markdown-text#admonitiontitles) of `EnrichedMarkdownText`: a type left out keeps its English title, and an empty string shows the icon alone.

<PropInfo type="AdmonitionTitles" default="Note, Tip, Important, Warning, Caution" />

### `linkRegex`

A custom [regular expression](https://developer.mozilla.org/en-US/docs/Web/JavaScript/Guide/Regular_expressions) for [auto-link detection](#onlinkdetected): the input tests typed text against it and turns matches into Markdown links. Pass `null` to disable auto-link detection entirely, or omit the prop to use the built-in URL matcher.

<PropInfo type="RegExp | null" typeHref="https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/RegExp" default="built-in URL matcher" />

By default, URLs like `google.com`, `www.google.com`, and `https://google.com` are detected when followed by a space or newline. Bare domains and `www.` prefixes are normalized with `https://` (e.g. `google.com` becomes `[google.com](https://google.com)`).

:::note
When a manual link ([`setLink`](#setlinkurl-string) / [`insertLink`](#insertlinktext-string-url-string)) overlaps an auto-detected one, the manual link wins. Auto-link detection skips ranges that already contain a manual link.
:::

<LivePreview src={LinkRegexSrc} unavailable unavailableReason={nativeOnly} />

### `mentionIndicators`

Trigger characters that start a mention flow (e.g. `['@', '#']`). Typing one begins a mention; the [mention events](#onstartmention) and [`insertMention`](#insertmentiondisplaytext-string-url-string) drive the suggestion UI.

<PropInfo type="string[]" default="[]" />

:::note
See the [Mentions guide](/rich-text-formatting/mentions) for the full setup: events, ref methods, and per-pattern styling with `markdownStyle.linkVariants`.
:::

<LivePreview src={MentionsSrc} unavailable unavailableReason={nativeOnly} />

### `contextMenuItems`

Custom items added to the text selection context menu. They appear before the system actions and are hidden when `visible: false`. Available on iOS, Android, and macOS (iOS requires 16+; earlier versions ignore the prop).

<PropInfo type="ContextMenuItem[]" />

```ts
interface ContextMenuItem {
  /** Label shown in the context menu. */
  text: string;
  /** SF Symbol name for the item icon (iOS/macOS only; ignored on Android). */
  icon?: string;
  onPress: (event: {
    /** The selected text at the time of the press. */
    text: string;
    /** Absolute character range of the selection within the full content. */
    selection: { start: number; end: number };
    /** Active formatting styles at the time of the press. */
    styleState: StyleState;
  }) => void;
  /** When false, the item is not shown. Defaults to true. */
  visible?: boolean;
}
```

<LivePreview src={ContextMenuItemsSrc} unavailable unavailableReason={nativeOnly} />

### `selectionMenuConfig`

Controls the built-in items in the text selection menu - the **Format** submenu and the **Copy as Markdown** action - and lets you localize their labels. Custom app actions are controlled separately with [`contextMenuItems`](#contextmenuitems). Each item takes `{ enabled, label }`: `enabled` toggles visibility and `label` overrides the English default. Available on iOS, Android, and macOS (iOS requires 16+; earlier versions ignore the prop).

<PropInfo type="InputSelectionMenuConfig" default="{}" />

```ts
interface InputSelectionMenuConfig {
  /** The "Format" submenu. @default { enabled: true, label: "Format" } */
  format?: { enabled?: boolean; label?: string };
  /** "Copy as Markdown" action. @default { enabled: true, label: "Copy as Markdown" } */
  copyAsMarkdown?: { enabled?: boolean; label?: string };
}
```

:::note
System **Cut / Copy / Paste / Select All** come from the platform and are already localized by the device language - they are not exposed through this prop.
:::

<LivePreview src={SelectionMenuConfigSrc} unavailable unavailableReason={nativeOnly} />

### `formatMenuConfig`

Controls which items appear inside the **Format** submenu, and each item's label. Only effective while `selectionMenuConfig.format` is enabled (the default). Same `{ enabled, label }` shape as above. Available on iOS, Android, and macOS (iOS requires 16+; earlier versions ignore the prop).

<PropInfo type="FormatMenuConfig" default="{}" />

```ts
interface FormatMenuConfig {
  /** @default { enabled: true, label: "Bold" } */
  bold?: { enabled?: boolean; label?: string };
  /** @default { enabled: true, label: "Italic" } */
  italic?: { enabled?: boolean; label?: string };
  /** @default { enabled: true, label: "Underline" } */
  underline?: { enabled?: boolean; label?: string };
  /** @default { enabled: true, label: "Strikethrough" } */
  strikethrough?: { enabled?: boolean; label?: string };
  /** @default { enabled: true, label: "Spoiler" } */
  spoiler?: { enabled?: boolean; label?: string };
  /** @default { enabled: true, label: "Link" } */
  link?: { enabled?: boolean; label?: string };
}
```

<LivePreview src={FormatMenuConfigSrc} unavailable unavailableReason={nativeOnly} />

### `writingDirection` <IosBadge /> {#writingdirection}

Paragraph writing direction. iOS only.

:::important
Android's `EditText` resolves direction per paragraph via the platform Bidi heuristic (`TEXT_DIRECTION_FIRST_STRONG`) and is unaffected by this prop.
:::

<PropInfo type="'auto' | 'ltr' | 'rtl' | 'first-strong'" default="'first-strong'" />

- `'first-strong'` **(default)**: library extension. Each paragraph resolves its base direction from its first strong directional character, so mixed Arabic/Hebrew/English content right-aligns correctly as you type. Neutral-only paragraphs fall back to the view's resolved layout direction. Mirrors Android.
- `'auto'`: React Native parity. TextKit follows the app's `userInterfaceLayoutDirection`; mixed-direction paragraphs do not auto-resolve.
- `'ltr'` / `'rtl'`: force the base direction on every paragraph.

:::note
The **placeholder** follows the host view's layout direction, not this prop. For an RTL placeholder, wrap the input in `<View style={{ direction: 'rtl' }}>` or set `I18nManager.forceRTL(true)`. See [RTL support](/user-experience/rtl) for the full behavior.
:::

<LivePreview src={WritingDirectionSrc} unavailable unavailableReason={nativeOnly} />

### `hitSlop`

Extends the touchable area around the input for the [press handlers](#onpress), so a tap that lands just outside the view still focuses it. Same as [`hitSlop`](https://reactnative.dev/docs/view#hitslop) on React Native `View` and `TextInput`.

<PropInfo type="ViewProps['hitSlop']" typeHref="https://reactnative.dev/docs/view#hitslop" />

### `rejectResponderTermination` <IosBadge /> {#rejectrespondertermination}

When `true`, an ancestor `ScrollView` or `Pressable` cannot take the touch responder away from the input mid-press. Same as [`rejectResponderTermination`](https://reactnative.dev/docs/textinput#rejectrespondertermination) on React Native `TextInput`.

<PropInfo type="boolean" default="true" />

## Events

Every event below is an optional callback prop. Content-reading events fire whenever the relevant part of the input changes.

### `onChangeText`

Fires when the plain text changes. Returns the text **without** Markdown syntax.

<PropInfo type="(text: string) => void" />

<LivePreview src={OnChangeTextSrc} />

### `onChangeMarkdown`

Fires when the Markdown representation changes. Returns the full Markdown string.

<PropInfo type="(markdown: string) => void" />

:::note
Producing the Markdown means rebuilding the whole document into a Markdown string on every change, which is not free. Unlike the other events - cheap byproducts of editing that always fire - this serialization runs **only when you pass the callback**, so omit it unless you actually need the Markdown live.
:::

<LivePreview src={OnChangeMarkdownSrc} />

### `onChangeSelection`

Fires when the selection changes. Useful when applying [links](#setlinkurl-string) to a range.

<PropInfo type="(selection: { start: number; end: number }) => void" />

<LivePreview src={OnChangeSelectionSrc} />

### `onChangeState`

Fires when the active style state changes. Each style reports `isActive`; `heading` additionally carries the cursor paragraph's `level`, and the list styles their nesting `depth`. `taskList` also carries `checked`, whether the task item at the start of the selection is ticked. `codeBlock` carries the block's `language`. `admonition` carries the `type` of the admonition at the cursor. `table` carries the `row` and `column` of the cell at the start of the selection, both starting at `0` (row `0` is the header), and the `alignment` of its column. `level` is a `HeadingLevel` (`1` to `6`) and is only meaningful while `heading.isActive` is true - it is never `0`, so test `isActive` rather than comparing the level.

<PropInfo type="(state: StyleState) => void" />

```ts
interface StyleState {
  bold: { isActive: boolean };
  italic: { isActive: boolean };
  underline: { isActive: boolean };
  strikethrough: { isActive: boolean };
  spoiler: { isActive: boolean };
  link: { isActive: boolean };
  // Heading level of the cursor's paragraph. Read `isActive` to find out
  // whether the paragraph is a heading at all - `level` is never 0.
  heading: { isActive: boolean; level: HeadingLevel }; // 1 | 2 | 3 | 4 | 5 | 6
  // `depth` is the 0-based nesting level and is only meaningful while
  // `isActive` is true (it is 0 when the cursor is not in a list).
  unorderedList: { isActive: boolean; depth: number };
  orderedList: { isActive: boolean; depth: number };
  blockquote: { isActive: boolean };
  // `type` is 'note' when `isActive` is false. `blockquote.isActive` is false
  // in an admonition.
  admonition: { isActive: boolean; type: AdmonitionType };
  // `language` is the word after the opening fence, or "" when there is none.
  codeBlock: { isActive: boolean; language: string };
  taskList: { isActive: boolean; depth: number; checked: boolean };
  table: {
    isActive: boolean;
    row: number;
    column: number;
    alignment: 'left' | 'center' | 'right' | 'none';
  };
}
```

<LivePreview src={OnChangeStateSrc} />

### `onChangeHistoryState` <WebBadge /> {#onchangehistorystate}

Fires when whether [`undo()`](#undo) or [`redo()`](#redo) has a step to take changes. It fires only when one of the two values flips, not on every edit, so it is cheap to drive toolbar buttons from. Part of the [web editor](/react-native/guides/web-editor#undo-and-redo); iOS and Android never call it.

<PropInfo type="(state: { canUndo: boolean; canRedo: boolean }) => void" />

### `onKeyPress`

Fires on every keystroke, **before** the change is applied - mirroring React Native `TextInput`'s `onKeyPress`. `nativeEvent.key` is the pressed character or a named key: `Backspace`, `Enter`, `Tab` (iOS additionally reports `Escape`).

<PropInfo type="(e: NativeSyntheticEvent<OnKeyPressEvent>) => void" />

```ts
interface OnKeyPressEvent {
  key: string; // the pressed character, or a named key: Backspace, Enter, Tab, Escape (iOS)
}
```

This is the one callback on this page that hands you the raw `NativeSyntheticEvent`, so read the key from `e.nativeEvent.key`; every other callback is unwrapped in JS and gives you a plain value.

:::note
On Android, the key reported for soft-keyboard input can lag actual typing when autocomplete suggestions are involved. Paste operations do not fire this event on **any** platform - paste is intercepted before the delegate that emits the key.
:::

<LivePreview src={OnKeyPressSrc} unavailable unavailableReason={nativeOnly} />

### `onCaretRectChange`

Fires when the caret's pixel position changes (typing, selection change, content reflow). The rect is relative to the input's top-left corner, in density-independent pixels. The native side diffs the rect before emitting, so redundant events are suppressed. For one-off queries, use [`getCaretRect`](#getcaretrect-promisecaretrect) instead.

<PropInfo type="(rect: CaretRect) => void" />

```ts
interface CaretRect {
  x: number;
  y: number;
  width: number;
  height: number;
}
```

<LivePreview src={OnCaretRectChangeSrc} unavailable unavailableReason={nativeOnly} />

### `onLinkDetected`

Fires when [auto-link detection](#linkregex) turns typed text into a link. Fires only for **newly** detected links, not for ones that already existed and stayed unchanged.

<PropInfo type="(event: { text: string; url: string; start: number; end: number }) => void" />

<LivePreview src={OnLinkDetectedSrc} unavailable unavailableReason={nativeOnly} />

### `onStartMention`

Fires when a new mention flow starts (an indicator from [`mentionIndicators`](#mentionindicators) is typed).

<PropInfo type="(event: { indicator: string }) => void" />

:::note
`onStartMention`, [`onChangeMention`](#onchangemention), and [`onEndMention`](#onendmention) are the events of the mention flow; the example below shows all three together. For general information about mentions - trigger setup, the suggestion UI, ref methods, and per-pattern styling - see the [Mentions guide](/rich-text-formatting/mentions).
:::

<LivePreview src={MentionsSrc} unavailable unavailableReason={nativeOnly} />

### `onChangeMention`

Fires on every keystroke while a mention flow is active - use the running `text` to filter your suggestion list.

<PropInfo type="(event: { indicator: string; text: string }) => void" />

Part of the same flow - see the [mention example under `onStartMention`](#onstartmention).

### `onEndMention`

Fires when the active mention flow ends (a selection is inserted, or the token is dismissed).

<PropInfo type="(event: { indicator: string }) => void" />

Part of the same flow - see the [mention example under `onStartMention`](#onstartmention).

### `onFocus`

Fires when the input gains focus.

<PropInfo type="() => void" />

<LivePreview src={FocusBlurSrc} />

### `onBlur`

Fires when the input loses focus.

<PropInfo type="() => void" />

The [`onFocus` example](#onfocus) wires up both callbacks.

:::note
The input registers with React Native's text-input focus tracking (`TextInput.State`), so blur also happens through the platform's standard keyboard-dismiss paths: taps outside the input inside a `ScrollView` (per its [`keyboardShouldPersistTaps`](https://reactnative.dev/docs/scrollview#keyboardshouldpersisttaps)) and [`Keyboard.dismiss()`](https://reactnative.dev/docs/keyboard#dismiss).
:::

### `onPress`, `onPressIn`, `onPressOut` {#onpress}

Fire for taps on the input, like the same props on React Native [`TextInput`](https://reactnative.dev/docs/textinput#onpressin). The input claims the JS touch responder, so a tap that focuses it does **not** also fire the `onPress` of an ancestor [`Pressable`](https://reactnative.dev/docs/pressable). A tap focuses the input, unless [`editable`](#editable) is `false`. On Android the input focuses after `onPress` runs, without moving the selection. On iOS a tap on the padding or the [`hitSlop`](#hitslop) area also moves the caret, and a drag does not focus the input, so a scroll that starts on it leaves the keyboard dismissed.

<PropInfo type="(event: GestureResponderEvent) => unknown" typeHref="https://reactnative.dev/docs/pressevent" />

Use these three, together with [`hitSlop`](#hitslop) and [`rejectResponderTermination`](#rejectrespondertermination), rather than the raw responder props: press handling overrides the `onStartShouldSetResponder` / `onResponderGrant` family that the forwarded [`View`](https://reactnative.dev/docs/view#props) props would otherwise give you, exactly as it does on `TextInput`.

<LivePreview src={PressSrc} unavailable unavailableReason={nativeOnly} />

## Ref methods

All methods are called imperatively on a ref typed as `EnrichedMarkdownTextInputInstance`:

```tsx
const ref = useRef<EnrichedMarkdownTextInputInstance>(null);
// ...
ref.current?.toggleBold();
```

The instance also exposes the standard React Native host measurement methods (`measure`, `measureInWindow`, `measureLayout`).

:::note
The inline `toggle*` methods act on the **current selection**, or - when nothing is selected - queue the style so it applies to the next characters typed. The block methods (`toggleHeading`, list methods) act on the **whole paragraph** the cursor touches.
:::

### `focus()`

Focuses the input.

<LivePreview src={FocusBlurSrc} />

### `blur()`

Blurs the input. The [`focus()` example](#focus) above wires up both methods.

### `setValue(markdown: string)`

Replaces the entire content by parsing `markdown` and applying its formatting. This is how you set content after mount (`defaultValue` is only read once).

<LivePreview src={SetValueSrc} />

### `getMarkdown(): Promise<string>`

Returns the input's current content as a Markdown string. The result is a promise because the content is read from the native side.

<LivePreview src={GetMarkdownSrc} />

### `insertText(text: string)`

Parses `text` as Markdown and inserts it at the cursor, replacing the selection if there is one. In a code block the text is inserted as it is, without parsing. Leading and trailing newlines are preserved, so wrap block content in newlines to keep it on its own lines - `insertText('\n- item\n')` in the middle of `test` yields `te`, a `- item` bullet, and `st` on separate lines. An empty string is a no-op.

<LivePreview src={InsertTextSrc} />

### `copyToClipboard()`

Copies the full content to the system clipboard, as if the user selected all and pressed **Copy**. The selection is left unchanged, and calling it on an empty input is a no-op.

:::note
Both platforms write a dual representation: clean plain text for external paste targets, plus the Markdown source under a private type (an extra pasteboard type on iOS and macOS, a vendor MIME type on Android). Pasting back into an `EnrichedMarkdownTextInput` therefore restores the formatting on either platform, while external apps receive plain text.
:::

<LivePreview src={CopyToClipboardSrc} unavailable unavailableReason={nativeOnly} />

### `setSelection(start: number, end: number)`

Sets the selection range.

<LivePreview src={SetSelectionSrc} />

### `getCaretRect(): Promise<CaretRect>`

Resolves with the caret's current pixel position relative to the input. For continuous tracking, prefer [`onCaretRectChange`](#oncaretrectchange).

<LivePreview src={CaretSrc} />

### `toggleBold()`

Toggles bold on the current selection or cursor.

<LivePreview src={ToggleBoldSrc} />

### `toggleItalic()`

Toggles italic on the current selection or cursor.

<LivePreview src={ToggleItalicSrc} />

### `toggleUnderline()`

Toggles underline on the current selection or cursor.

<LivePreview src={ToggleUnderlineSrc} />

### `toggleStrikethrough()`

Toggles strikethrough on the current selection or cursor.

<LivePreview src={ToggleStrikethroughSrc} />

### `toggleSpoiler()`

Toggles spoiler on the current selection or cursor.

<LivePreview src={ToggleSpoilerSrc} />

### `toggleHeading(level: HeadingLevel)`

Toggles a heading of the given level (`1`-`6`, the `HeadingLevel` union) on the cursor's paragraph. Calling it with the level already applied turns the paragraph back into regular text.

:::note
Headings are single-line blocks. An emptied heading line stays a heading until you toggle it off, and pressing Enter at the end of a heading starts a regular paragraph (headings do not continue like list items).
:::

<LivePreview src={ToggleHeadingSrc} />

### `toggleUnorderedList()`

Turns every paragraph the selection touches into bullet items, or back into regular paragraphs. Toggling one list type onto a line carrying the other replaces it, keeping the nesting depth.

<LivePreview src={ToggleUnorderedListSrc} />

### `toggleOrderedList()`

Same as above for numbered items. Numbering derives from each item's position among its adjacent same-depth siblings, so it stays correct as items are added, removed, or reordered.

<LivePreview src={ToggleOrderedListSrc} />

### `toggleBlockquote()`

Turns every paragraph the selection touches into quote lines, or back into regular paragraphs. A heading or list item on those lines becomes a quote line. Return continues the quote; Return on an empty quote line ends it.

<LivePreview src={ToggleBlockquoteSrc} />

### `toggleAdmonition()`

Turns every paragraph the selection touches into an admonition of the given type, or back into regular paragraphs if they already are one of that type. Called with another type, it changes the type. The types are `'note'`, `'tip'`, `'important'`, `'warning'` and `'caution'`. A heading, list item or quote line on those lines becomes an admonition line.

An admonition is saved as a GitHub alert: a quote that starts with a line like `> [!NOTE]`. The input draws a bar in the type's color and a header with an icon and a title. The header is not text, so the cursor does not enter it. Return continues the admonition; Return on an empty admonition line ends it. Change the colors with [`blockquote.admonitions`](/react-native/api-reference/style-properties#editor-styles) and the titles with [`admonitionTitles`](#admonitiontitles).

<PropInfo type="(type: AdmonitionType) => void" />

<LivePreview src={ToggleAdmonitionSrc} />

### `toggleCodeBlock()`

Turns every paragraph the selection touches into code lines, or back into regular paragraphs. A heading, list item or quote line on those lines becomes a code line. Code lines next to each other are saved as one fenced code block.

Return continues the code block; Return on an empty last line ends it. Code is plain text: inline styles are removed from the lines, and pasted text is inserted as it is. The language after the opening fence is kept when Markdown is loaded and saved, and code with a language is [colored](#setcodeblocklanguage). On iOS and Android the keyboard does not capitalize or autocorrect code lines.

<LivePreview src={ToggleCodeBlockSrc} />

### `setCodeBlockLanguage()`

Sets the language of every code block the selection touches, for example `'ts'`. It applies to the whole block, wherever the cursor is in it. Only the first word is used, and an empty string removes the language. Outside a code block it does nothing.

Code with a language is colored as the user types, for the same [languages](/rich-text-formatting/code-highlighting#supported-languages) as in `EnrichedMarkdownText`. Change the colors with [`codeBlock.syntaxColors`](/react-native/api-reference/style-properties#editor-styles). Read the current language from `codeBlock.language` in [`onChangeState`](#onchangestate).

<PropInfo type="(language: string) => void" />

<LivePreview src={SetCodeBlockLanguageSrc} />

### `toggleTaskList()`

Turns every paragraph the selection touches into task items, or back into regular paragraphs. A bullet or numbered item becomes a task item at the same depth, and a heading, quote or code line becomes one at depth 0. New items are unticked.

A task item is a list item: Return, Backspace and Tab work as they do for bullets, and the item Return adds starts unticked. Tapping a checkbox ticks or unticks its item without moving the caret. A numbered task item (`1. [ ] a`) loads as a task item and is saved as `- [ ] a`, and numbered items below it start again from 1.

A tick is reported through [`onChangeMarkdown`](#onchangemarkdown). [`onChangeText`](#onchangetext) does not fire, because the text stays the same.

<LivePreview src={ToggleTaskListSrc} />

### `toggleTaskListItemChecked()`

Ticks or unticks the task items the selection touches. If the first of them is unticked, all of them are ticked; otherwise all are unticked. Other lines are left alone, and with no task item in the selection it does nothing. The [`toggleTaskList()` example](#toggletasklist) above includes a tick button.

### `indentList()`

Nests the current item one level deeper, up to a maximum depth of 5. On a non-list paragraph it starts a bullet list. Equivalent to **Tab** on a hardware keyboard.

<LivePreview src={IndentOutdentSrc} />

### `outdentList()`

Lifts the current item out one level. Outdenting a depth-0 item removes the bullet. Equivalent to **Shift+Tab**. The [`indentList()` example](#indentlist) above includes an outdent button.

:::note
Pressing **Return** inside an item starts a new item at the same depth; pressing it on an empty item exits the list. **Backspace** at the start of an item outdents it. List items are single-line: Markdown imported with multi-paragraph (loose) items keeps only each item's first line as a list item. An indented line below an item is saved as part of that item.
:::

### `undo()` <WebBadge /> {#undo}

Steps back over the last edit: typing up to a pause or a caret move, a run of Backspaces, a paste, a cut, a newline, an IME composition, or one formatting command. Text, formatting and selection all return to how they were before it. Part of the [web editor](/react-native/guides/web-editor#undo-and-redo), where **Cmd+Z** / **Ctrl+Z** and the browser's Edit menu do the same; a no-op on iOS and Android.

### `redo()` <WebBadge /> {#redo}

Re-applies the last step `undo()` took back. Any new edit clears what is left to redo. Part of the [web editor](/react-native/guides/web-editor#undo-and-redo), where **Cmd+Shift+Z** / **Ctrl+Shift+Z** / **Ctrl+Y** and the browser's Edit menu do the same; a no-op on iOS and Android.

### `setLink(url: string)`

Applies a link URL to the currently selected text.

<LivePreview src={SetLinkSrc} unavailable unavailableReason={nativeOnly} />

### `insertLink(text: string, url: string)`

Inserts a new link with the given text and URL at the cursor. Useful when there is no selection.

<LivePreview src={InsertLinkSrc} unavailable unavailableReason={nativeOnly} />

### `removeLink()`

Removes the link from the current selection.

<LivePreview src={RemoveLinkSrc} unavailable unavailableReason={nativeOnly} />

### `insertImage(url: string, alt?: string)`

Inserts an image at the cursor, replacing the selection if there is one. The image takes one character in the input, is drawn inline, and is saved as `![alt](url)`. `alt` defaults to an empty string.

Images in the Markdown passed to `defaultValue`, `setValue()` and `insertText()` load the same way. Backspace removes an image. Set the size of the box an image is drawn in with [`markdownStyle.inlineImage.size`](/react-native/api-reference/style-properties#editor-styles).

<LivePreview src={InsertImageSrc} />

### `insertTable(rows?: number, columns?: number)`

Inserts an empty table and puts the cursor in its first cell. `rows` and `columns` default to `2` and are limited to 1-64. The first row is the header. On an empty paragraph the table takes that line, otherwise it goes below the cursor's line. Next to another table, an empty line keeps the two apart. It does nothing when the cursor is already in a table.

Each row is one line of the input and is saved as a GFM table row. Return and Tab move to the next cell and add a row after the last one; Return on an empty last row ends the table. Backspace at the start of a cell moves to the previous cell, and in the first cell of a row with no text it removes the row. A cell holds one line of text with inline styles; the block commands leave table rows alone.

<LivePreview src={InsertTableSrc} />

### `insertTableRow()`

Adds an empty row below the cursor's row and puts the cursor in its first cell. Does nothing outside a table.

### `insertTableColumn()`

Adds an empty column to the right of the cursor's column and puts the cursor in the new cell of its row. Does nothing outside a table.

### `removeTableRow()`

Removes the cursor's row. Removing the only row removes the table and leaves an empty paragraph. Does nothing outside a table.

### `removeTableColumn()`

Removes the cursor's column from every row. Removing the only column removes the table and leaves an empty paragraph. Does nothing outside a table.

### `setTableColumnAlignment(alignment: TableColumnAlignment)`

Aligns the cursor's column. `alignment` is `'left'`, `'center'`, `'right'` or `'none'`, saved as `:--`, `:-:`, `--:` and `---`. Does nothing outside a table. The [`insertTable()` example](#inserttablerows-number-columns-number) above includes a button for it.

### `startMention(indicator: string)`

Programmatically starts a mention flow by inserting `indicator` at the cursor. The indicator must be listed in [`mentionIndicators`](#mentionindicators). Useful for toolbar buttons.

<LivePreview src={StartMentionSrc} unavailable unavailableReason={nativeOnly} />

### `insertMention(displayText: string, url: string)`

Replaces the active mention token with a formatted link, serialized as `[displayText](url)`. It is a **no-op unless a mention flow is active** - for a "recent mentions" button outside a flow, use [`insertLink`](#insertlinktext-string-url-string) instead. A trailing space is appended unless the next character is already whitespace, and the caret is parked after it.

<LivePreview src={MentionsSrc} unavailable unavailableReason={nativeOnly} />

## See also

- [Mentions](/rich-text-formatting/mentions) - trigger indicators, suggestion events, and per-pattern link styling.
- [EnrichedMarkdownText](/react-native/api-reference/enriched-markdown-text) - the read-only renderer that pairs with this input.
- [Style properties](/react-native/api-reference/style-properties) - all styleable properties, including a dark-mode recipe.
- [Testing with Jest](/react-native/guides/testing) - the shipped Jest mock for asserting on input, ref methods, and emitted Markdown.
- [RTL support](/user-experience/rtl) - right-to-left languages and per-element RTL behavior.
