import { EnrichedMarkdownText } from 'react-native-enriched-markdown';
import { View, StyleSheet, useColorScheme } from 'react-native';
import { useMemo } from 'react';
import { defaultMarkdownStyle } from './theme';

const markdown =
  'The killer was ||the butler|| all along. Tap the spoiler to reveal it.';

export default function App() {
  const isDark = useColorScheme() === 'dark';
  const markdownStyle = useMemo(() => defaultMarkdownStyle(isDark), [isDark]);

  return (
    <View style={styles.container}>
      <EnrichedMarkdownText
        markdown={markdown}
        markdownStyle={markdownStyle}
        // 'particles' (default) animates a particle overlay; 'solid' paints an
        // opaque rectangle (Discord-style). Both support tap-to-reveal.
        spoilerOverlay="particles"
      />
    </View>
  );
}

const styles = StyleSheet.create({
  container: { gap: 12 },
});
