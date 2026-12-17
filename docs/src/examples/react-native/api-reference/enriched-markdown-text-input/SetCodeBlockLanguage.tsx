import { useRef, useState } from 'react';
import { View, Button, StyleSheet, useColorScheme } from 'react-native';
import {
  EnrichedMarkdownTextInput,
  type EnrichedMarkdownTextInputInstance,
  type StyleState,
} from 'react-native-enriched-markdown';
import { defaultInputColors, defaultInputMarkdownStyle } from './theme';

const LANGUAGES = [
  { title: 'TypeScript', language: 'ts' },
  { title: 'Python', language: 'python' },
  { title: 'None', language: '' },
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
        defaultValue={'```ts\nconst answer: number = 42; // the answer\n```'}
        onChangeState={setState}
        style={{ ...styles.input, ...defaultInputColors(isDark) }}
      />
      <View style={styles.languages}>
        {LANGUAGES.map(({ title, language }) => (
          <Button
            key={title}
            title={title}
            color={state?.codeBlock.language === language ? 'green' : 'gray'}
            disabled={!state?.codeBlock.isActive}
            onPress={() => ref.current?.setCodeBlockLanguage(language)}
          />
        ))}
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  container: { gap: 8 },
  languages: { flexDirection: 'row', gap: 8 },
  input: { fontSize: 18, padding: 12, minHeight: 130 },
});
