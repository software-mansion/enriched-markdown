import { useRef, useState } from 'react';
import { View, Button, StyleSheet, useColorScheme } from 'react-native';
import {
  EnrichedMarkdownTextInput,
  type AdmonitionType,
  type EnrichedMarkdownTextInputInstance,
  type StyleState,
} from 'react-native-enriched-markdown';
import { defaultInputColors, defaultInputMarkdownStyle } from './theme';

const TYPES: { title: string; type: AdmonitionType }[] = [
  { title: 'Note', type: 'note' },
  { title: 'Tip', type: 'tip' },
  { title: 'Warning', type: 'warning' },
];

export default function App() {
  const isDark = useColorScheme() === 'dark';
  const ref = useRef<EnrichedMarkdownTextInputInstance>(null);
  const [state, setState] = useState<StyleState | null>(null);

  return (
    <View style={styles.container}>
      <EnrichedMarkdownTextInput
        markdownStyle={defaultInputMarkdownStyle(isDark)}
        ref={ref}
        defaultValue={'> [!NOTE]\n> Save your work before you update.'}
        onChangeState={setState}
        style={{ ...styles.input, ...defaultInputColors(isDark) }}
      />
      <View style={styles.types}>
        {TYPES.map(({ title, type }) => (
          <Button
            key={type}
            title={title}
            color={
              state?.admonition.isActive && state.admonition.type === type
                ? 'green'
                : 'gray'
            }
            onPress={() => ref.current?.toggleAdmonition(type)}
          />
        ))}
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  container: { gap: 8 },
  types: { flexDirection: 'row', gap: 8 },
  input: { fontSize: 18, padding: 12, minHeight: 110 },
});
