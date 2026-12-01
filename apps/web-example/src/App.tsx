import { useState } from 'react';
import {
  EnrichedMarkdownText,
  EnrichedMarkdownTextInput,
} from 'react-native-enriched-markdown';
import { sampleMarkdown } from './sampleMarkdown';

type Tab = 'renderer' | 'editor';

export function App() {
  const [tab, setTab] = useState<Tab>('renderer');
  const [markdown, setMarkdown] = useState(
    '## Try it\n\nType **markdown** here.'
  );

  return (
    <main style={styles.page}>
      <header style={styles.header}>
        <strong>enriched-markdown · web-only (Vite, no React Native)</strong>
        <nav style={styles.tabs}>
          {(['renderer', 'editor'] as const).map((value) => (
            <button
              key={value}
              type="button"
              aria-pressed={tab === value}
              onClick={() => setTab(value)}
              style={{
                ...styles.tab,
                ...(tab === value ? styles.tabActive : null),
              }}
            >
              {value === 'renderer' ? 'Renderer' : 'Editor'}
            </button>
          ))}
        </nav>
      </header>

      {tab === 'renderer' ? (
        <EnrichedMarkdownText markdown={sampleMarkdown} testID="renderer" />
      ) : (
        <section style={styles.editor}>
          <EnrichedMarkdownTextInput
            defaultValue={markdown}
            onChangeMarkdown={setMarkdown}
            style={styles.input}
          />
          <pre style={styles.output}>{markdown}</pre>
        </section>
      )}
    </main>
  );
}

const styles = {
  page: {
    maxWidth: 760,
    margin: '0 auto',
    padding: '16px',
    fontFamily: 'system-ui, sans-serif',
  },
  header: {
    display: 'flex',
    flexWrap: 'wrap',
    gap: 12,
    alignItems: 'center',
    justifyContent: 'space-between',
    marginBottom: 16,
  },
  tabs: { display: 'flex', gap: 4 },
  tab: {
    padding: '6px 12px',
    border: '1px solid #D1D5DB',
    borderRadius: 6,
    background: '#FFFFFF',
    cursor: 'pointer',
  },
  tabActive: {
    background: '#111827',
    borderColor: '#111827',
    color: '#FFFFFF',
  },
  editor: { display: 'grid', gap: 12 },
  input: {
    minHeight: 160,
    padding: 12,
    border: '1px solid #D1D5DB',
    borderRadius: 8,
  },
  output: {
    margin: 0,
    padding: 12,
    background: '#F9FAFB',
    borderRadius: 8,
    whiteSpace: 'pre-wrap',
  },
} satisfies Record<string, React.CSSProperties>;
