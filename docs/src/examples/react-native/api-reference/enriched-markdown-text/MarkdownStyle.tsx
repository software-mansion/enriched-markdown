import { EnrichedMarkdownText } from 'react-native-enriched-markdown';
import { View, StyleSheet, useColorScheme } from 'react-native';
import { useMemo } from 'react';
import { defaultMarkdownStyle } from './theme';

const markdown = `# Styled heading

A paragraph with **bold**, *italic*, and \`inline code\`.

> A blockquote to show the border and background [with link](https://docs.swmansion.com/react-native-reanimated).

- First item
- Second item
`;

export default function App() {
  const isDark = useColorScheme() === 'dark';

  // Start from the shared default palette, then override just the elements you want.
  const markdownStyle = useMemo(
    () => ({
      ...defaultMarkdownStyle(isDark),
      h1: { fontSize: 26, color: isDark ? '#57b495' : '#3f9e82' },
      link: { color: isDark ? '#e0699f' : '#c2185b' },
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
