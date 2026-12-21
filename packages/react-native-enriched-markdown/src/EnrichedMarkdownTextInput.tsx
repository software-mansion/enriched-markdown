import {
  useCallback,
  useEffect,
  useImperativeHandle,
  useLayoutEffect,
  useMemo,
  useRef,
} from 'react';
import type React from 'react';
import EnrichedMarkdownTextInputNativeComponent, {
  Commands,
  type NativeProps,
  type OnChangeTextEvent,
  type OnChangeMarkdownEvent,
  type OnChangeSelectionEvent,
  type OnChangeStateEvent,
  type OnChangeHistoryStateEvent,
  type OnKeyPressEvent,
  type OnRequestMarkdownResultEvent,
  type OnRequestCaretRectResultEvent,
  type OnCaretRectChangeEvent,
  type OnContextMenuItemPressEvent,
  type OnLinkDetected,
  type OnStartMentionEvent,
  type OnChangeMentionEvent,
  type OnEndMentionEvent,
} from './EnrichedMarkdownTextInputNativeComponent';
export type {
  ContextMenuItem,
  FormatMenuConfig,
  InputSelectionMenuConfig,
  MarkdownShortcutsConfig,
  OnChangeMentionEvent,
  OnEndMentionEvent,
  OnKeyPressEvent,
  OnLinkDetected,
  OnStartMentionEvent,
} from './types/sharedInputTypes';
import type {
  ContextMenuItem,
  FormatMenuConfig,
  InputSelectionMenuConfig,
  MarkdownShortcutsConfig,
} from './types/sharedInputTypes';
import type {
  GestureResponderEvent,
  HostInstance,
  NativeSyntheticEvent,
  TextInputProps,
  ViewProps,
  TextStyle,
  StyleProp,
  ColorValue,
} from 'react-native';
import { Platform } from 'react-native';
import { toAdmonitionType, useAdmonitionTitles } from './admonitionDefaults';
import { toCodeBlockLanguage } from './codeBlockLanguage';
import { toHeadingLevel } from './headingLevel';
import {
  DEFAULT_TABLE_COLUMNS,
  DEFAULT_TABLE_ROWS,
  toTableColumnAlignment,
  toTableSize,
} from './tableAlignment';
import { normalizeMarkdownShortcuts } from './normalizeMarkdownShortcuts';
import { normalizeMarkdownTextInputStyle } from './normalizeMarkdownTextInputStyle';
import { normalizeMenuItem } from './normalizeMenuItem';
import { toNativeRegexConfig } from './utils/regexParser';
import { TextInputState } from './utils/textInputState';
import { usePressability } from './utils/usePressability';
import type { RefObject } from 'react';
import type { AdmonitionTitles } from './types/admonitionTitles';
import type {
  CaretRect,
  HeadingLevel,
  HistoryState,
  MarkdownTextInputInstance,
  StyleState,
  TableColumnAlignment,
} from './types/MarkdownTextInputInstance';
import type {
  HeadingStyle,
  LinkStyle,
  MarkdownTextInputStyle,
} from './types/MarkdownTextInputStyle';

type NativeRef = HostInstance;

export type {
  HeadingLevel,
  HistoryState,
  StyleState,
  CaretRect,
  TableColumnAlignment,
};
export type { HeadingStyle, LinkStyle, MarkdownTextInputStyle };
export type EnrichedMarkdownTextInputInstance =
  MarkdownTextInputInstance<HostInstance>;

export interface EnrichedMarkdownTextInputProps
  extends
    Omit<ViewProps, 'style' | 'children'>,
    // Same press props as React Native TextInput; `hitSlop` comes from ViewProps.
    Pick<
      TextInputProps,
      'onPress' | 'onPressIn' | 'onPressOut' | 'rejectResponderTermination'
    > {
  ref?: RefObject<EnrichedMarkdownTextInputInstance | null>;
  defaultValue?: string;
  placeholder?: string;
  placeholderTextColor?: ColorValue;
  editable?: boolean;
  autoFocus?: boolean;
  scrollEnabled?: boolean;
  /**
   * Converts markdown block prefixes typed at the start of a paragraph into
   * blocks, the way Notion, Bear and Obsidian do: `#`–`######` + space becomes
   * a heading, `-`/`*`/`+` + space a bullet item, `1.` (or `1)`) + space a
   * numbered item, `>` + space a quote, three backticks + space a code block,
   * `[ ]` (or `[x]`) + space a task item, `[!NOTE]` + space on a quote line an
   * admonition. The prefix and its space are removed
   * from the text. `true` enables all seven; pass a {@link MarkdownShortcutsConfig} to enable a subset. Off by default so apps that treat `#` or `-` as literal text
   * (tags, dashes) see no change.
   * @default false
   */
  markdownShortcuts?: boolean | MarkdownShortcutsConfig;
  /**
   * The title above each admonition, by type. Omitted types keep the English
   * title; an empty string shows the icon only.
   */
  admonitionTitles?: AdmonitionTitles;
  autoCapitalize?: string;
  multiline?: boolean;
  cursorColor?: ColorValue;
  selectionColor?: ColorValue;
  /**
   * Color of the selection handles (drag anchors).
   * No-op on API levels below 29.
   *
   * @platform android
   */
  selectionHandleColor?: ColorValue;
  markdownStyle?: MarkdownTextInputStyle;
  style?: StyleProp<TextStyle>;
  onChangeText?: (text: string) => void;
  onChangeMarkdown?: (markdown: string) => void;
  onChangeSelection?: (selection: { start: number; end: number }) => void;
  onChangeState?: (state: StyleState) => void;
  /**
   * Whether `undo()` and `redo()` have a step to take. Web-only for now:
   * never called on iOS and Android.
   */
  onChangeHistoryState?: (state: HistoryState) => void;
  onKeyPress?: (e: NativeSyntheticEvent<OnKeyPressEvent>) => void;
  onCaretRectChange?: (rect: CaretRect) => void;
  onLinkDetected?: (event: OnLinkDetected) => void;
  mentionIndicators?: string[];
  onStartMention?: (event: OnStartMentionEvent) => void;
  onChangeMention?: (event: OnChangeMentionEvent) => void;
  onEndMention?: (event: OnEndMentionEvent) => void;
  onFocus?: () => void;
  onBlur?: () => void;
  contextMenuItems?: ContextMenuItem[];
  /**
   * Controls built-in items in the text selection context menu.
   * Omitting the prop or any field reproduces today's exact menu.
   * Custom app-provided actions are controlled separately via `contextMenuItems`.
   * @default { format: true, copyAsMarkdown: true }
   * @platform ios, android, macos
   */
  selectionMenuConfig?: InputSelectionMenuConfig;
  /**
   * Controls which items appear inside the Format submenu.
   * Only effective when `selectionMenuConfig.format` is `true` (the default).
   * Omitting the prop or any field shows all items.
   * @default { bold: true, italic: true, underline: true, strikethrough: true, spoiler: true, link: true }
   * @platform ios, android, macos
   */
  formatMenuConfig?: FormatMenuConfig;
  linkRegex?: RegExp | null;
  /**
   * Paragraph writing direction.
   * - `'first-strong'` (default): resolves each paragraph from its first strong
   *   directional character. Neutral-only paragraphs fall back to the view's
   *   resolved layout direction (inherits ancestor `direction` style). Library
   *   extension — matches Android's `TEXT_DIRECTION_FIRST_STRONG`.
   * - `'auto'`: React Native parity. iOS TextKit follows the app's
   *   `userInterfaceLayoutDirection`; mixed-direction paragraphs do not
   *   auto-resolve.
   * - `'ltr'` / `'rtl'`: force base direction on every paragraph.
   *
   * Android ignores this prop; the platform's `EditText` always uses
   * `TEXT_DIRECTION_FIRST_STRONG` per paragraph.
   * @default 'first-strong'
   * @platform ios
   */
  writingDirection?: 'auto' | 'ltr' | 'rtl' | 'first-strong';
}

type PendingRequest<T> = {
  resolve: (value: T) => void;
  reject: (error: Error) => void;
};

function getNativeRef(ref: React.RefObject<NativeRef | null>): NativeRef {
  if (ref.current == null) {
    throw new Error(
      'EnrichedMarkdownTextInput: native ref is not attached. Ensure the component is mounted.'
    );
  }
  return ref.current;
}

export const EnrichedMarkdownTextInput = ({
  ref,
  markdownStyle,
  style,
  defaultValue,
  placeholder,
  placeholderTextColor,
  editable = true,
  autoFocus = false,
  scrollEnabled = true,
  markdownShortcuts,
  admonitionTitles,
  autoCapitalize = 'sentences',
  multiline = true,
  cursorColor,
  selectionColor,
  selectionHandleColor,
  onChangeText,
  onChangeMarkdown,
  onChangeSelection,
  onChangeState,
  onChangeHistoryState,
  onKeyPress,
  onCaretRectChange,
  onLinkDetected,
  mentionIndicators,
  onStartMention,
  onChangeMention,
  onEndMention,
  onFocus,
  onBlur,
  onPress,
  onPressIn,
  onPressOut,
  hitSlop,
  rejectResponderTermination = true,
  contextMenuItems,
  selectionMenuConfig,
  formatMenuConfig,
  linkRegex: _linkRegex,
  writingDirection = 'first-strong',
  ...rest
}: EnrichedMarkdownTextInputProps) => {
  const nativeRef = useRef<NativeRef | null>(null);
  // Freeze `defaultValue` at mount (RN TextInput semantics): post-mount changes are ignored.
  const initialDefaultValue = useRef(defaultValue).current;

  const nextRequestId = useRef(1);
  const pendingRequests = useRef(new Map<number, PendingRequest<string>>());
  const pendingCaretRectRequests = useRef(
    new Map<number, PendingRequest<CaretRect>>()
  );

  const contextMenuCallbacksRef = useRef<
    Map<string, ContextMenuItem['onPress']>
  >(new Map());

  useEffect(() => {
    const callbacksMap = new Map<string, ContextMenuItem['onPress']>();
    if (contextMenuItems) {
      for (const item of contextMenuItems) {
        callbacksMap.set(item.text, item.onPress);
      }
    }
    contextMenuCallbacksRef.current = callbacksMap;
  }, [contextMenuItems]);

  const nativeContextMenuItems = useMemo(
    () =>
      contextMenuItems
        ?.filter((item) => item.visible !== false)
        .map((item) => ({ text: item.text, icon: item.icon })),
    [contextMenuItems]
  );

  useEffect(() => {
    const pending = pendingRequests.current;
    const pendingCaretRect = pendingCaretRectRequests.current;
    return () => {
      const err = new Error('Component unmounted');
      pending.forEach(({ reject }) => reject(err));
      pending.clear();
      pendingCaretRect.forEach(({ reject }) => reject(err));
      pendingCaretRect.clear();
    };
  }, []);

  /**
   * Mirrors the built-in TextInput's TextInputState integration so scroll
   * containers' keyboardShouldPersistTaps logic and Keyboard.dismiss treat
   * this input like a native TextInput. See utils/textInputState.ts for the
   * full rationale. The unmount cleanup blurs through blurTextInput so both
   * the registry entry and the native focus are released, matching the
   * TextInput unmount path.
   */
  useLayoutEffect(() => {
    const instance = nativeRef.current;
    if (instance == null) return;

    TextInputState.registerInput(instance);
    return () => {
      if (TextInputState.currentlyFocusedInput() === instance) {
        TextInputState.blurTextInput(instance);
      }
      TextInputState.unregisterInput(instance);
    };
  }, []);

  const normalizedStyle = normalizeMarkdownTextInputStyle(markdownStyle);

  const normalizedSelectionMenuConfig = useMemo(() => {
    const format = normalizeMenuItem(
      selectionMenuConfig?.format,
      true,
      'Format'
    );
    const copyAsMarkdown = normalizeMenuItem(
      selectionMenuConfig?.copyAsMarkdown,
      true,
      'Copy as Markdown'
    );
    return {
      format: format.enabled,
      formatLabel: format.label,
      copyAsMarkdown: copyAsMarkdown.enabled,
      copyAsMarkdownLabel: copyAsMarkdown.label,
    };
  }, [selectionMenuConfig]);

  const normalizedFormatMenuConfig = useMemo(() => {
    const bold = normalizeMenuItem(formatMenuConfig?.bold, true, 'Bold');
    const italic = normalizeMenuItem(formatMenuConfig?.italic, true, 'Italic');
    const underline = normalizeMenuItem(
      formatMenuConfig?.underline,
      true,
      'Underline'
    );
    const strikethrough = normalizeMenuItem(
      formatMenuConfig?.strikethrough,
      true,
      'Strikethrough'
    );
    const spoiler = normalizeMenuItem(
      formatMenuConfig?.spoiler,
      true,
      'Spoiler'
    );
    const link = normalizeMenuItem(formatMenuConfig?.link, true, 'Link');
    return {
      bold: bold.enabled,
      boldLabel: bold.label,
      italic: italic.enabled,
      italicLabel: italic.label,
      underline: underline.enabled,
      underlineLabel: underline.label,
      strikethrough: strikethrough.enabled,
      strikethroughLabel: strikethrough.label,
      spoiler: spoiler.enabled,
      spoilerLabel: spoiler.label,
      link: link.enabled,
      linkLabel: link.label,
    };
  }, [formatMenuConfig]);

  const normalizedMarkdownShortcuts = useMemo(
    () => normalizeMarkdownShortcuts(markdownShortcuts),
    [markdownShortcuts]
  );

  const resolvedAdmonitionTitles = useAdmonitionTitles(admonitionTitles);

  const linkRegex = useMemo(
    () => toNativeRegexConfig(_linkRegex),
    [_linkRegex]
  );

  const handleLinkDetected = useCallback(
    (e: NativeSyntheticEvent<OnLinkDetected>) => {
      const { text, url, start, end } = e.nativeEvent;
      onLinkDetected?.({ text, url, start, end });
    },
    [onLinkDetected]
  );

  const handleChangeText = useCallback(
    (e: NativeSyntheticEvent<OnChangeTextEvent>) => {
      onChangeText?.(e.nativeEvent.value);
    },
    [onChangeText]
  );

  const handleChangeMarkdown = useCallback(
    (e: NativeSyntheticEvent<OnChangeMarkdownEvent>) => {
      onChangeMarkdown?.(e.nativeEvent.value);
    },
    [onChangeMarkdown]
  );

  const handleChangeSelection = useCallback(
    (e: NativeSyntheticEvent<OnChangeSelectionEvent>) => {
      const { start, end } = e.nativeEvent;
      onChangeSelection?.({ start, end });
    },
    [onChangeSelection]
  );

  const handleChangeState = useCallback(
    (e: NativeSyntheticEvent<OnChangeStateEvent>) => {
      const {
        bold,
        italic,
        underline,
        strikethrough,
        spoiler,
        link,
        heading,
        unorderedList,
        orderedList,
        blockquote,
        admonition,
        codeBlock,
        taskList,
        table,
      } = e.nativeEvent;
      onChangeState?.({
        bold,
        italic,
        underline,
        strikethrough,
        spoiler,
        link,
        heading: { ...heading, level: toHeadingLevel(heading.level) },
        unorderedList,
        orderedList,
        blockquote,
        admonition: { ...admonition, type: toAdmonitionType(admonition.type) },
        codeBlock,
        taskList,
        table: {
          ...table,
          alignment: toTableColumnAlignment(table.alignment),
        },
      });
    },
    [onChangeState]
  );

  const handleChangeHistoryState = useCallback(
    (e: NativeSyntheticEvent<OnChangeHistoryStateEvent>) => {
      const { canUndo, canRedo } = e.nativeEvent;
      onChangeHistoryState?.({ canUndo, canRedo });
    },
    [onChangeHistoryState]
  );

  const handleCaretRectChange = useCallback(
    (e: NativeSyntheticEvent<OnCaretRectChangeEvent>) => {
      const { x, y, width, height } = e.nativeEvent;
      onCaretRectChange?.({ x, y, width, height });
    },
    [onCaretRectChange]
  );

  const handleStartMention = useCallback(
    (e: NativeSyntheticEvent<OnStartMentionEvent>) => {
      onStartMention?.(e.nativeEvent);
    },
    [onStartMention]
  );

  const handleChangeMention = useCallback(
    (e: NativeSyntheticEvent<OnChangeMentionEvent>) => {
      onChangeMention?.(e.nativeEvent);
    },
    [onChangeMention]
  );

  const handleEndMention = useCallback(
    (e: NativeSyntheticEvent<OnEndMentionEvent>) => {
      onEndMention?.(e.nativeEvent);
    },
    [onEndMention]
  );

  const handleFocus = useCallback(() => {
    TextInputState.focusInput(nativeRef.current);
    onFocus?.();
  }, [onFocus]);

  const handleBlur = useCallback(() => {
    TextInputState.blurInput(nativeRef.current);
    onBlur?.();
  }, [onBlur]);

  /**
   * React Native TextInput attaches usePressability to the native host so taps
   * claim the JS touch responder and ancestor Pressable handlers do not also
   * run.
   * https://github.com/react/react-native/blob/v0.86.2/packages/react-native/Libraries/Components/TextInput/TextInput.js#L582-L616
   */
  const pressabilityConfig = useMemo(
    () => ({
      cancelable:
        Platform.OS === 'ios' ? !rejectResponderTermination : undefined,
      hitSlop,
      onPress: (event: GestureResponderEvent) => {
        onPress?.(event);
        if (editable !== false && Platform.OS !== 'ios') {
          // Same call TextInput's host focus() makes. It matters when the press
          // lands outside the native view, e.g. in the hitSlop area. On iOS the
          // native view takes those touches itself.
          TextInputState.focusTextInput(nativeRef.current);
        }
      },
      onPressIn,
      onPressOut,
    }),
    [
      editable,
      hitSlop,
      onPress,
      onPressIn,
      onPressOut,
      rejectResponderTermination,
    ]
  );

  // TextInput handles onBlur and onFocus events
  // so omitting onBlur and onFocus pressability handlers here.
  //
  // Same logic as https://github.com/react/react-native/blob/v0.86.2/packages/react-native/Libraries/Components/TextInput/TextInput.js#L629
  const {
    // eslint-disable-next-line @typescript-eslint/no-unused-vars
    onBlur: _onBlur,
    // eslint-disable-next-line @typescript-eslint/no-unused-vars
    onFocus: _onFocus,
    ...pressabilityHandlers
  } = usePressability(pressabilityConfig) ?? {};

  const handleRequestMarkdownResult = useCallback(
    (e: NativeSyntheticEvent<OnRequestMarkdownResultEvent>) => {
      const { requestId, markdown } = e.nativeEvent;
      const pending = pendingRequests.current.get(requestId);
      if (!pending) return;

      pending.resolve(markdown);
      pendingRequests.current.delete(requestId);
    },
    []
  );

  const handleRequestCaretRectResult = useCallback(
    (e: NativeSyntheticEvent<OnRequestCaretRectResultEvent>) => {
      const { requestId, x, y, width, height } = e.nativeEvent;
      const pending = pendingCaretRectRequests.current.get(requestId);
      if (!pending) return;

      pending.resolve({ x, y, width, height });
      pendingCaretRectRequests.current.delete(requestId);
    },
    []
  );

  const handleContextMenuItemPress = useCallback(
    (e: NativeSyntheticEvent<OnContextMenuItemPressEvent>) => {
      const {
        itemText,
        selectedText,
        selectionStart,
        selectionEnd,
        styleState,
      } = e.nativeEvent;
      const callback = contextMenuCallbacksRef.current.get(itemText);
      callback?.({
        text: selectedText,
        selection: { start: selectionStart, end: selectionEnd },
        styleState: {
          ...styleState,
          heading: {
            ...styleState.heading,
            level: toHeadingLevel(styleState.heading.level),
          },
          admonition: {
            ...styleState.admonition,
            type: toAdmonitionType(styleState.admonition.type),
          },
          table: {
            ...styleState.table,
            alignment: toTableColumnAlignment(styleState.table.alignment),
          },
        },
      });
    },
    []
  );

  useImperativeHandle(ref, () => {
    const node = getNativeRef(nativeRef);
    // Codegen's ViewRef resolves to `never` with RN 0.84's function-based
    // HostComponent type — the cast is safe at runtime.
    const commandRef = node as Parameters<(typeof Commands)['focus']>[0];
    return {
      measure: (callback) => node.measure(callback),
      measureInWindow: (callback) => node.measureInWindow(callback),
      measureLayout: (relativeToNativeNode, onSuccess, onFail) =>
        node.measureLayout(relativeToNativeNode, onSuccess, onFail),
      focus: () => Commands.focus(commandRef),
      blur: () => Commands.blur(commandRef),
      setValue: (markdown) => Commands.setValue(commandRef, markdown),
      setSelection: (start, end) =>
        Commands.setSelection(commandRef, start, end),
      toggleBold: () => Commands.toggleBold(commandRef),
      toggleItalic: () => Commands.toggleItalic(commandRef),
      toggleUnderline: () => Commands.toggleUnderline(commandRef),
      toggleStrikethrough: () => Commands.toggleStrikethrough(commandRef),
      toggleSpoiler: () => Commands.toggleSpoiler(commandRef),
      toggleHeading: (level) => Commands.toggleHeading(commandRef, level),
      toggleUnorderedList: () => Commands.toggleUnorderedList(commandRef),
      toggleOrderedList: () => Commands.toggleOrderedList(commandRef),
      toggleBlockquote: () => Commands.toggleBlockquote(commandRef),
      toggleAdmonition: (type) =>
        Commands.toggleAdmonition(commandRef, toAdmonitionType(type)),
      toggleCodeBlock: () => Commands.toggleCodeBlock(commandRef),
      setCodeBlockLanguage: (language) =>
        Commands.setCodeBlockLanguage(
          commandRef,
          toCodeBlockLanguage(language)
        ),
      toggleTaskList: () => Commands.toggleTaskList(commandRef),
      toggleTaskListItemChecked: () =>
        Commands.toggleTaskListItemChecked(commandRef),
      indentList: () => Commands.indentList(commandRef),
      outdentList: () => Commands.outdentList(commandRef),
      setLink: (url) => Commands.setLink(commandRef, url),
      insertLink: (text, url) => Commands.insertLink(commandRef, text, url),
      insertText: (text) => Commands.insertText(commandRef, text),
      insertImage: (url, alt = '') =>
        Commands.insertImage(commandRef, url, alt),
      insertTable: (rows, columns) =>
        Commands.insertTable(
          commandRef,
          toTableSize(rows, DEFAULT_TABLE_ROWS),
          toTableSize(columns, DEFAULT_TABLE_COLUMNS)
        ),
      insertTableRow: () => Commands.insertTableRow(commandRef),
      insertTableColumn: () => Commands.insertTableColumn(commandRef),
      removeTableRow: () => Commands.removeTableRow(commandRef),
      removeTableColumn: () => Commands.removeTableColumn(commandRef),
      setTableColumnAlignment: (alignment) =>
        Commands.setTableColumnAlignment(
          commandRef,
          toTableColumnAlignment(alignment)
        ),
      insertMention: (displayText, url) =>
        Commands.insertMention(commandRef, displayText, url),
      startMention: (indicator) => Commands.startMention(commandRef, indicator),
      removeLink: () => Commands.removeLink(commandRef),
      copyToClipboard: () => Commands.copyToClipboard(commandRef),
      undo: () => Commands.undo(commandRef),
      redo: () => Commands.redo(commandRef),
      getMarkdown: () =>
        new Promise<string>((resolve, reject) => {
          const requestId = nextRequestId.current++;
          pendingRequests.current.set(requestId, { resolve, reject });
          Commands.requestMarkdown(commandRef, requestId);
        }),
      getCaretRect: () =>
        new Promise<CaretRect>((resolve, reject) => {
          const requestId = nextRequestId.current++;
          pendingCaretRectRequests.current.set(requestId, {
            resolve,
            reject,
          });
          Commands.requestCaretRect(commandRef, requestId);
        }),
    };
  });

  return (
    <EnrichedMarkdownTextInputNativeComponent
      ref={nativeRef}
      style={style}
      markdownStyle={normalizedStyle}
      defaultValue={initialDefaultValue}
      placeholder={placeholder}
      placeholderTextColor={placeholderTextColor}
      editable={editable}
      autoFocus={autoFocus}
      scrollEnabled={scrollEnabled}
      markdownShortcuts={normalizedMarkdownShortcuts}
      admonitionTitles={resolvedAdmonitionTitles}
      autoCapitalize={autoCapitalize}
      multiline={multiline}
      cursorColor={cursorColor}
      selectionColor={selectionColor}
      selectionHandleColor={selectionHandleColor}
      isOnChangeMarkdownSet={onChangeMarkdown !== undefined}
      onChangeText={handleChangeText as NativeProps['onChangeText']}
      onChangeMarkdown={handleChangeMarkdown as NativeProps['onChangeMarkdown']}
      onChangeSelection={
        handleChangeSelection as NativeProps['onChangeSelection']
      }
      onChangeState={handleChangeState as NativeProps['onChangeState']}
      onChangeHistoryState={
        handleChangeHistoryState as NativeProps['onChangeHistoryState']
      }
      onInputKeyPress={onKeyPress as NativeProps['onInputKeyPress']}
      onLinkDetected={handleLinkDetected as NativeProps['onLinkDetected']}
      onInputFocus={handleFocus as NativeProps['onInputFocus']}
      onInputBlur={handleBlur as NativeProps['onInputBlur']}
      onRequestMarkdownResult={
        handleRequestMarkdownResult as NativeProps['onRequestMarkdownResult']
      }
      onRequestCaretRectResult={
        handleRequestCaretRectResult as NativeProps['onRequestCaretRectResult']
      }
      onCaretRectChange={
        handleCaretRectChange as NativeProps['onCaretRectChange']
      }
      contextMenuItems={nativeContextMenuItems}
      selectionMenuConfig={normalizedSelectionMenuConfig}
      formatMenuConfig={normalizedFormatMenuConfig}
      mentionIndicators={mentionIndicators}
      onContextMenuItemPress={
        handleContextMenuItemPress as NativeProps['onContextMenuItemPress']
      }
      linkRegex={linkRegex}
      writingDirection={writingDirection}
      onStartMention={handleStartMention as NativeProps['onStartMention']}
      onChangeMention={handleChangeMention as NativeProps['onChangeMention']}
      onEndMention={handleEndMention as NativeProps['onEndMention']}
      // Explicitly pass through hitSlop because the native view subclasses
      // RCTViewComponentView and makes use of hitSlop too
      hitSlop={hitSlop}
      {...rest}
      {...pressabilityHandlers}
    />
  );
};

export default EnrichedMarkdownTextInput;
