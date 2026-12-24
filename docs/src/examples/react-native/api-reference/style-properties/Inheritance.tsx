import { EnrichedMarkdownText } from 'react-native-enriched-markdown';
import { View, StyleSheet, useColorScheme } from 'react-native';
import { useMemo } from 'react';
import { defaultMarkdownStyle } from './theme';

const markdown = `## Heading with **bold** and a [link](https://docs.swmansion.com)

- List item with *italic* and \`inline code\`
`;

export default function App() {
  const isDark = useColorScheme() === 'dark';

  // Only the two blocks set size and color. The inline elements below leave
  // those unset, so each inherits its block's size and adds only its own
  // emphasis: strong -> bold, em -> italic, link -> its color + underline,
  // code -> a background chip. Color inheritance has two exceptions: link and
  // code carry their own default color, so they do not follow the block.
  const markdownStyle = useMemo(() => {
    const base = defaultMarkdownStyle(isDark);
    const headingColor = isDark ? '#7dd3fc' : '#1d4ed8';
    const listColor = isDark ? '#9ca3af' : '#6b7280';

    return {
      ...base,
      h2: { fontSize: 24, color: headingColor },
      list: { fontSize: 16, color: listColor },
      strong: {},
      em: {},
      link: { color: isDark ? '#f0abfc' : '#c026d3', underline: true },
      code: {
        color: isDark ? '#ff7aa2' : '#e01e5a',
        backgroundColor: isDark ? '#25322d' : '#e6f4ee',
        borderColor: isDark ? '#315049' : '#bfe3db',
      },
    };
  }, [isDark]);

  return (
    <View style={styles.container}>
      <EnrichedMarkdownText markdown={markdown} markdownStyle={markdownStyle} />
    </View>
  );
}

const styles = StyleSheet.create({
  container: { gap: 12 },
});
