import {
  Modal,
  Pressable,
  ScrollView,
  Text,
  TouchableOpacity,
  StyleSheet,
  View,
} from 'react-native';

export const PLAIN_TEXT_LABEL = 'Plain text';

const CODE_LANGUAGES = [
  '',
  'bash',
  'c',
  'css',
  'go',
  'html',
  'java',
  'javascript',
  'json',
  'markdown',
  'python',
  'rust',
  'tsx',
  'typescript',
  'yaml',
];

interface CodeLanguageModalProps {
  visible: boolean;
  language: string;
  onClose: () => void;
  onSelect: (language: string) => void;
}

export function CodeLanguageModal({
  visible,
  language,
  onClose,
  onSelect,
}: CodeLanguageModalProps) {
  return (
    <Modal
      visible={visible}
      transparent
      animationType="fade"
      onRequestClose={onClose}
    >
      <View style={styles.overlay}>
        <Pressable style={styles.backdrop} onPress={onClose} />
        <View style={styles.menu}>
          <ScrollView>
            {CODE_LANGUAGES.map((name) => {
              const isActive = name === language;
              return (
                <TouchableOpacity
                  key={name}
                  style={[styles.item, isActive && styles.itemActive]}
                  onPress={() => onSelect(name)}
                  testID={`code-language-${name || 'plain'}`}
                >
                  <Text style={styles.itemText}>
                    {name || PLAIN_TEXT_LABEL}
                  </Text>
                  {isActive && <Text style={styles.itemText}>✓</Text>}
                </TouchableOpacity>
              );
            })}
          </ScrollView>
        </View>
      </View>
    </Modal>
  );
}

const styles = StyleSheet.create({
  overlay: {
    flex: 1,
    justifyContent: 'center',
    alignItems: 'center',
  },
  backdrop: {
    ...StyleSheet.absoluteFill,
    backgroundColor: 'rgba(0, 0, 0, 0.4)',
  },
  menu: {
    width: 240,
    maxHeight: '70%',
    backgroundColor: '#FFFFFF',
    borderRadius: 12,
    overflow: 'hidden',
  },
  item: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    paddingHorizontal: 16,
    paddingVertical: 10,
  },
  itemActive: {
    backgroundColor: '#E2F8EB',
  },
  itemText: {
    color: '#001A72',
    fontSize: 15,
  },
});
