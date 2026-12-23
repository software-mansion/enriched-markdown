import { useRef } from 'react';
import { View, Button, StyleSheet, useColorScheme } from 'react-native';
import {
  EnrichedMarkdownTextInput,
  type EnrichedMarkdownTextInputInstance,
} from 'react-native-enriched-markdown';
import { defaultInputColors, defaultInputMarkdownStyle } from './theme';

export default function App() {
  const isDark = useColorScheme() === 'dark';
  const ref = useRef<EnrichedMarkdownTextInputInstance>(null);

  return (
    <View style={styles.container}>
      <EnrichedMarkdownTextInput
        markdownStyle={{
          ...defaultInputMarkdownStyle(isDark),
          thematicBreak: { color: isDark ? '#57b495' : '#3f9e82', height: 2 },
        }}
        ref={ref}
        defaultValue={'Above the rule\n\n---\nBelow the rule. Put the cursor somewhere and add another one.'}
        style={{ ...styles.input, ...defaultInputColors(isDark) }}
      />
      <Button title="Insert rule" onPress={() => ref.current?.insertHorizontalRule()} />
    </View>
  );
}

const styles = StyleSheet.create({
  container: { gap: 8 },
  input: { fontSize: 18, padding: 12, minHeight: 140 },
});
