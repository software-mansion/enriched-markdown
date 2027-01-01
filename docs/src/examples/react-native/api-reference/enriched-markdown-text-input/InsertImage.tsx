import { useRef } from 'react';
import { View, Button, StyleSheet, useColorScheme } from 'react-native';
import {
  EnrichedMarkdownTextInput,
  type EnrichedMarkdownTextInputInstance,
} from 'react-native-enriched-markdown';
import { defaultInputColors, defaultInputMarkdownStyle } from './theme';

const ICON_URL = 'https://picsum.photos/id/30/40/40';

export default function App() {
  const isDark = useColorScheme() === 'dark';
  const ref = useRef<EnrichedMarkdownTextInputInstance>(null);

  return (
    <View style={styles.container}>
      <EnrichedMarkdownTextInput
        markdownStyle={defaultInputMarkdownStyle(isDark)}
        ref={ref}
        defaultValue={`An image ![icon](${ICON_URL}) sits in the line. Add one more: `}
        style={{ ...styles.input, ...defaultInputColors(isDark) }}
      />
      <Button title="Insert image" onPress={() => ref.current?.insertImage(ICON_URL, 'icon')} />
    </View>
  );
}

const styles = StyleSheet.create({
  container: { gap: 8 },
  input: { fontSize: 18, padding: 12, minHeight: 96 },
});
