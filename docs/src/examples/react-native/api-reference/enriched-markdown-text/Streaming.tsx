import { EnrichedMarkdownText } from 'react-native-enriched-markdown';
import { useEffect, useState } from 'react';

const full =
  'Half-written **bold text** and `inline code` never show their markers while the answer streams in.';

export default function App() {
  const [markdown, setMarkdown] = useState('');

  // Reveal the text one word at a time to imitate an LLM stream.
  useEffect(() => {
    const words = full.split(' ');
    let i = 0;
    const id = setInterval(() => {
      i += 1;
      setMarkdown(words.slice(0, i).join(' '));
      if (i >= words.length) clearInterval(id);
    }, 250);
    return () => clearInterval(id);
  }, []);

  // Streaming ends once the whole text has arrived.
  return (
    <EnrichedMarkdownText
      markdown={markdown}
      streaming={markdown.length < full.length}
    />
  );
}
