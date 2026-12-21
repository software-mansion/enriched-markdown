import { useCallback, useRef, useState } from 'react';
import {
  Text,
  ScrollView,
  TouchableOpacity,
  StyleSheet,
  type StyleProp,
  type ViewStyle,
} from 'react-native';
import {
  type AdmonitionType,
  type EnrichedMarkdownTextInputInstance,
  type StyleState,
  type TableColumnAlignment,
} from 'react-native-enriched-markdown';
import { CodeLanguageModal, PLAIN_TEXT_LABEL } from './CodeLanguageModal';
import { LinkModal } from './LinkModal';
import BoldIcon from '../assets/icons/format_bold_24dp.svg';
import ItalicIcon from '../assets/icons/format_italic_24dp.svg';
import UnderlineIcon from '../assets/icons/format_underlined_24dp.svg';
import StrikethroughIcon from '../assets/icons/strikethrough_s_24dp.svg';
import SpoilerIcon from '../assets/icons/visibility_off_24dp.svg';
import AddLinkIcon from '../assets/icons/add_link_24dp.svg';

interface FormattingToolbarProps {
  state: StyleState | null;
  inputRef: React.RefObject<EnrichedMarkdownTextInputInstance | null>;
  hasSelection: boolean;
  mentionIndicators?: string[];
  style?: StyleProp<ViewStyle>;
  testID?: string;
}

const ICON_COLOR = '#001A72';
const ICON_SIZE = 18;

const ITEMS = [
  {
    styleKey: 'bold',
    action: 'toggleBold',
    icon: <BoldIcon width={ICON_SIZE} height={ICON_SIZE} color={ICON_COLOR} />,
  },
  {
    styleKey: 'italic',
    action: 'toggleItalic',
    icon: (
      <ItalicIcon width={ICON_SIZE} height={ICON_SIZE} color={ICON_COLOR} />
    ),
  },
  {
    styleKey: 'underline',
    action: 'toggleUnderline',
    icon: (
      <UnderlineIcon width={ICON_SIZE} height={ICON_SIZE} color={ICON_COLOR} />
    ),
  },
  {
    styleKey: 'strikethrough',
    action: 'toggleStrikethrough',
    icon: (
      <StrikethroughIcon
        width={ICON_SIZE}
        height={ICON_SIZE}
        color={ICON_COLOR}
      />
    ),
  },
  {
    styleKey: 'spoiler',
    action: 'toggleSpoiler',
    icon: (
      <SpoilerIcon width={ICON_SIZE} height={ICON_SIZE} color={ICON_COLOR} />
    ),
  },
] as const;

const LINK_ICON = (
  <AddLinkIcon width={ICON_SIZE} height={ICON_SIZE} color={ICON_COLOR} />
);

const HEADING_LEVELS = [1, 2, 3, 4, 5, 6] as const;
const SAMPLE_IMAGE_URL = 'https://picsum.photos/id/30/40/40';

const TABLE_ACTIONS = [
  { key: 'row-add', label: '+R', action: 'insertTableRow' },
  { key: 'column-add', label: '+C', action: 'insertTableColumn' },
  { key: 'row-remove', label: '−R', action: 'removeTableRow' },
  { key: 'column-remove', label: '−C', action: 'removeTableColumn' },
] as const;

const NEXT_ALIGNMENT: Record<TableColumnAlignment, TableColumnAlignment> = {
  none: 'left',
  left: 'center',
  center: 'right',
  right: 'none',
};

const NEXT_ADMONITION: Record<AdmonitionType, AdmonitionType> = {
  note: 'tip',
  tip: 'important',
  important: 'warning',
  warning: 'caution',
  caution: 'note',
};

const ALIGNMENT_LABELS: Record<TableColumnAlignment, string> = {
  none: '≡',
  left: '≡L',
  center: '≡C',
  right: '≡R',
};

export function FormattingToolbar({
  state,
  inputRef,
  hasSelection,
  mentionIndicators,
  style,
  testID,
}: FormattingToolbarProps) {
  const [linkModalVisible, setLinkModalVisible] = useState(false);
  const [languageModalVisible, setLanguageModalVisible] = useState(false);
  const selectionAtOpen = useRef(false);

  const handleLinkButtonPress = useCallback(() => {
    if (state?.link.isActive) {
      inputRef.current?.removeLink();
    } else {
      selectionAtOpen.current = hasSelection;
      setLinkModalVisible(true);
    }
  }, [state?.link.isActive, hasSelection, inputRef]);

  const handleLinkSubmit = useCallback(
    (text: string, url: string) => {
      setLinkModalVisible(false);
      if (!url) return;
      if (selectionAtOpen.current) {
        inputRef.current?.setLink(url);
      } else {
        inputRef.current?.insertLink(text, url);
      }
    },
    [inputRef]
  );

  const handleLanguageSelect = useCallback(
    (language: string) => {
      setLanguageModalVisible(false);
      inputRef.current?.setCodeBlockLanguage(language);
    },
    [inputRef]
  );

  return (
    <>
      <ScrollView
        horizontal
        showsHorizontalScrollIndicator={false}
        keyboardShouldPersistTaps="always"
        style={[styles.toolbarScroll, style]}
        contentContainerStyle={styles.toolbar}
        testID={testID}
      >
        {ITEMS.map(({ styleKey, action, icon }) => (
          <TouchableOpacity
            key={styleKey}
            style={[
              styles.toolbarButton,
              state?.[styleKey].isActive && styles.toolbarButtonActive,
            ]}
            onPress={() => inputRef.current?.[action]()}
            testID={`toolbar-${styleKey}`}
          >
            {icon}
          </TouchableOpacity>
        ))}
        {HEADING_LEVELS.map((level) => (
          <TouchableOpacity
            key={`h${level}`}
            style={[
              styles.toolbarButton,
              state?.heading.isActive &&
                state.heading.level === level &&
                styles.toolbarButtonActive,
            ]}
            onPress={() => inputRef.current?.toggleHeading(level)}
            testID={`toolbar-h${level}`}
          >
            <Text style={styles.headingButtonText}>{`H${level}`}</Text>
          </TouchableOpacity>
        ))}
        <TouchableOpacity
          style={[
            styles.toolbarButton,
            state?.unorderedList.isActive && styles.toolbarButtonActive,
          ]}
          onPress={() => inputRef.current?.toggleUnorderedList()}
          testID="toolbar-unordered-list"
        >
          <Text style={styles.headingButtonText}>•</Text>
        </TouchableOpacity>
        <TouchableOpacity
          style={[
            styles.toolbarButton,
            state?.orderedList.isActive && styles.toolbarButtonActive,
          ]}
          onPress={() => inputRef.current?.toggleOrderedList()}
          testID="toolbar-ordered-list"
        >
          <Text style={styles.headingButtonText}>1.</Text>
        </TouchableOpacity>
        <TouchableOpacity
          style={[
            styles.toolbarButton,
            state?.taskList.isActive && styles.toolbarButtonActive,
          ]}
          onPress={() => inputRef.current?.toggleTaskList()}
          testID="toolbar-task-list"
        >
          <Text style={styles.headingButtonText}>☐</Text>
        </TouchableOpacity>
        <TouchableOpacity
          style={[
            styles.toolbarButton,
            state?.blockquote.isActive && styles.toolbarButtonActive,
          ]}
          onPress={() => inputRef.current?.toggleBlockquote()}
          testID="toolbar-blockquote"
        >
          <Text style={styles.headingButtonText}>❝</Text>
        </TouchableOpacity>
        <TouchableOpacity
          style={[
            styles.toolbarButton,
            state?.admonition.isActive && styles.toolbarButtonActive,
          ]}
          onPress={() =>
            inputRef.current?.toggleAdmonition(state?.admonition.type ?? 'note')
          }
          testID="toolbar-admonition"
        >
          <Text style={styles.headingButtonText}>ⓘ</Text>
        </TouchableOpacity>
        {state?.admonition.isActive && (
          <TouchableOpacity
            style={styles.toolbarButton}
            onPress={() =>
              inputRef.current?.toggleAdmonition(
                NEXT_ADMONITION[state.admonition.type]
              )
            }
            testID="toolbar-admonition-type"
          >
            <Text style={styles.headingButtonText}>
              {`${state.admonition.type} ▸`}
            </Text>
          </TouchableOpacity>
        )}
        <TouchableOpacity
          style={[
            styles.toolbarButton,
            state?.codeBlock.isActive && styles.toolbarButtonActive,
          ]}
          onPress={() => inputRef.current?.toggleCodeBlock()}
          testID="toolbar-code-block"
        >
          <Text style={styles.headingButtonText}>{'</>'}</Text>
        </TouchableOpacity>
        {state?.codeBlock.isActive && (
          <TouchableOpacity
            style={styles.toolbarButton}
            onPress={() => setLanguageModalVisible(true)}
            testID="toolbar-code-language"
          >
            <Text style={styles.headingButtonText}>
              {`${state.codeBlock.language || PLAIN_TEXT_LABEL} ▾`}
            </Text>
          </TouchableOpacity>
        )}
        <TouchableOpacity
          style={styles.toolbarButton}
          onPress={() => inputRef.current?.outdentList()}
          testID="toolbar-outdent"
        >
          <Text style={styles.headingButtonText}>⇤</Text>
        </TouchableOpacity>
        <TouchableOpacity
          style={styles.toolbarButton}
          onPress={() => inputRef.current?.indentList()}
          testID="toolbar-indent"
        >
          <Text style={styles.headingButtonText}>⇥</Text>
        </TouchableOpacity>
        <TouchableOpacity
          style={[
            styles.toolbarButton,
            state?.link.isActive && styles.toolbarButtonActive,
          ]}
          onPress={handleLinkButtonPress}
          testID="toolbar-link"
        >
          {LINK_ICON}
        </TouchableOpacity>
        {mentionIndicators?.map((indicator) => (
          <TouchableOpacity
            key={indicator}
            style={[styles.toolbarButton, styles.mentionButton]}
            onPress={() => inputRef.current?.startMention(indicator)}
            testID={`toolbar-mention-${indicator}`}
          >
            <Text style={styles.mentionButtonText}>{indicator}</Text>
          </TouchableOpacity>
        ))}
        <TouchableOpacity
          style={styles.toolbarButton}
          onPress={() =>
            inputRef.current?.insertImage(SAMPLE_IMAGE_URL, 'icon')
          }
          testID="toolbar-image"
        >
          <Text style={styles.headingButtonText}>▣</Text>
        </TouchableOpacity>
        <TouchableOpacity
          style={[
            styles.toolbarButton,
            state?.table.isActive && styles.toolbarButtonActive,
          ]}
          onPress={() => inputRef.current?.insertTable()}
          testID="toolbar-table"
        >
          <Text style={styles.headingButtonText}>▦</Text>
        </TouchableOpacity>
        {state?.table.isActive && (
          <>
            {TABLE_ACTIONS.map(({ key, label, action }) => (
              <TouchableOpacity
                key={key}
                style={styles.toolbarButton}
                onPress={() => inputRef.current?.[action]()}
                testID={`toolbar-table-${key}`}
              >
                <Text style={styles.headingButtonText}>{label}</Text>
              </TouchableOpacity>
            ))}
            <TouchableOpacity
              style={styles.toolbarButton}
              onPress={() =>
                inputRef.current?.setTableColumnAlignment(
                  NEXT_ALIGNMENT[state.table.alignment]
                )
              }
              testID="toolbar-table-align"
            >
              <Text style={styles.headingButtonText}>
                {ALIGNMENT_LABELS[state.table.alignment]}
              </Text>
            </TouchableOpacity>
          </>
        )}
      </ScrollView>
      <LinkModal
        visible={linkModalVisible}
        initialText=""
        initialUrl=""
        onClose={() => setLinkModalVisible(false)}
        onSubmit={handleLinkSubmit}
      />
      <CodeLanguageModal
        visible={languageModalVisible}
        language={state?.codeBlock.language ?? ''}
        onClose={() => setLanguageModalVisible(false)}
        onSelect={handleLanguageSelect}
      />
    </>
  );
}

const styles = StyleSheet.create({
  toolbarScroll: {
    flexGrow: 0,
    borderTopWidth: StyleSheet.hairlineWidth,
    borderTopColor: '#E5E7EB',
    backgroundColor: '#F9FAFB',
  },
  toolbar: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 4,
    paddingHorizontal: 10,
    paddingVertical: 8,
  },
  toolbarButton: {
    minWidth: 34,
    height: 30,
    borderRadius: 6,
    justifyContent: 'center',
    alignItems: 'center',
    paddingHorizontal: 6,
    backgroundColor: 'transparent',
  },
  toolbarButtonActive: {
    backgroundColor: '#E2F8EB',
  },
  mentionButton: {
    backgroundColor: '#E2F8EB',
  },
  mentionButtonText: {
    color: ICON_COLOR,
    fontWeight: '700',
    fontSize: 15,
  },
  headingButtonText: {
    color: ICON_COLOR,
    fontWeight: '700',
    fontSize: 14,
  },
});
