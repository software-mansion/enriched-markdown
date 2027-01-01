import { EnrichedMarkdownText } from 'react-native-enriched-markdown';
import { View, StyleSheet, useColorScheme } from 'react-native';
import { useMemo } from 'react';
import { defaultMarkdownStyle } from './theme';

const markdown = `Given ||x|| = 2, the unit vector is x/2.

Run make || make clean || echo failed.`;

export default function App() {
  const isDark = useColorScheme() === 'dark';
  const markdownStyle = useMemo(() => defaultMarkdownStyle(isDark), [isDark]);

  return (
    <View style={styles.container}>
      <EnrichedMarkdownText
        markdown={markdown}
        markdownStyle={markdownStyle}
        // On by default - set it to true to conceal the text between each pair
        // of double bars.
        md4cFlags={{ spoilers: false }}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  container: { gap: 12 },
});
