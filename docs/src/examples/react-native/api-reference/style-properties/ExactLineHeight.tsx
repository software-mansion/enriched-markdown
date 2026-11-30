import { EnrichedMarkdownText } from 'react-native-enriched-markdown';
import { View, StyleSheet, useColorScheme } from 'react-native';
import { useMemo } from 'react';
import { defaultMarkdownStyle } from './theme';

const markdown = `# Display headlines sit on a tight grid

Letter spacing opens up small body text, and an exact line height keeps every
line on the rhythm the design asks for.`;

export default function App() {
  const isDark = useColorScheme() === 'dark';

  // A 40pt heading on a 40pt line. 'exact' keeps each line at lineHeight on
  // iOS and Android, as React Native Text does; 'minimum' lets it grow.
  const markdownStyle = useMemo(
    () => ({
      ...defaultMarkdownStyle(isDark),
      h1: {
        ...defaultMarkdownStyle(isDark).h1,
        fontSize: 40,
        lineHeight: 40,
        letterSpacing: -0.8,
        lineHeightMode: 'exact' as const,
        marginBottom: 12,
      },
      paragraph: {
        ...defaultMarkdownStyle(isDark).paragraph,
        fontSize: 16,
        lineHeight: 22,
        letterSpacing: 0.5,
        lineHeightMode: 'exact' as const,
      },
    }),
    [isDark]
  );

  return (
    <View style={styles.container}>
      <EnrichedMarkdownText markdown={markdown} markdownStyle={markdownStyle} />
    </View>
  );
}

const styles = StyleSheet.create({
  container: { gap: 12 },
});
