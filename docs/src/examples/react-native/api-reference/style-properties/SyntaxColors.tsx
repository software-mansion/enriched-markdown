import { EnrichedMarkdownText } from 'react-native-enriched-markdown';
import { View, StyleSheet, useColorScheme } from 'react-native';
import { useMemo } from 'react';
import { defaultMarkdownStyle } from './theme';

const markdown = `\`\`\`tsx
function greet(name: string) {
  // build the greeting
  const message = 'Hello, ' + name;
  return message;
}
\`\`\`
`;

export default function App() {
  const isDark = useColorScheme() === 'dark';

  // syntaxColors recolors individual token types, here with a One Dark
  // palette. Omitted tokens keep the default palette; operator, punctuation,
  // variable and embedded inherit the code block's base color.
  const markdownStyle = useMemo(() => {
    const base = defaultMarkdownStyle(isDark);

    return {
      ...base,
      codeBlock: {
        ...base.codeBlock,
        syntaxColors: {
          keyword: '#C678DD',
          string: '#98C379',
          comment: '#7F848E',
          function: '#61AFEF',
          type: '#E5C07B',
        },
      },
    };
  }, [isDark]);

  return (
    <View style={styles.container}>
      <EnrichedMarkdownText
        markdown={markdown}
        markdownStyle={markdownStyle}
        flavor="github"
      />
    </View>
  );
}

const styles = StyleSheet.create({
  container: { gap: 12 },
});
