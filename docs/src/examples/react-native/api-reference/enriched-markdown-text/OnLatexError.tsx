import {
  EnrichedMarkdownText,
  type LatexErrorEvent,
} from 'react-native-enriched-markdown';
import { View, Text, StyleSheet, useColorScheme } from 'react-native';
import { useState, useMemo } from 'react';
import { defaultMarkdownStyle } from './theme';

const markdown =
  'Valid: $E = mc^2$\n\nInvalid inline: $\\nosuchcommand$\n\n$$\\frac{1}{\\bogus}$$';

export default function App() {
  const isDark = useColorScheme() === 'dark';
  const markdownStyle = useMemo(() => defaultMarkdownStyle(isDark), [isDark]);
  const [failures, setFailures] = useState<LatexErrorEvent[]>([]);

  return (
    <View style={styles.container}>
      <EnrichedMarkdownText
        markdown={markdown}
        markdownStyle={markdownStyle}
        // Fires once per failing expression per instance. The formula still
        // renders, so this callback is for reporting, not recovery.
        onLatexError={failure => setFailures(all => [...all, failure])}
      />
      {failures.map(({ source, message, displayMode }) => (
        <Text key={`${displayMode}:${source}`} style={styles.status}>
          {`${displayMode ? 'Block' : 'Inline'} ${source}: ${message ?? 'no message'}`}
        </Text>
      ))}
    </View>
  );
}

const styles = StyleSheet.create({
  container: { gap: 12 },
  status: { fontSize: 14, fontStyle: 'italic', color: '#8a90a6' },
});
