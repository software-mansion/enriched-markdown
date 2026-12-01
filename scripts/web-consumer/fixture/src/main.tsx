import { useState } from 'react';
import { createRoot } from 'react-dom/client';
import katex from 'katex';
import {
  EnrichedMarkdownText,
  EnrichedMarkdownTextInput,
  registerKaTeX,
  type EnrichedMarkdownTextProps,
  type MarkdownStyle,
  type StreamingConfig,
} from 'react-native-enriched-markdown';

registerKaTeX(katex);

const style: MarkdownStyle = { h1: { color: '#111827' } };
// Generic like the native entry's, so shared code compiles against both.
const streaming: StreamingConfig<string> = { animation: 'fade' };
const props: EnrichedMarkdownTextProps = {
  markdown: '# Hello\n\nMath: $x^2$',
  markdownStyle: style,
};

function App() {
  const [markdown, setMarkdown] = useState('');
  return (
    <main data-streaming={String(Boolean(streaming))}>
      <EnrichedMarkdownText {...props} />
      <EnrichedMarkdownTextInput onChangeMarkdown={setMarkdown} />
      <pre>{markdown}</pre>
    </main>
  );
}

createRoot(document.getElementById('root')!).render(<App />);
