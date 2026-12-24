/**
 * @jest-environment jsdom
 */
import { act } from 'react';
import { createRoot } from 'react-dom/client';
import { TextEncoder } from 'util';
import { prepareHighlighting } from '../codeHighlight';
import { GRAMMAR_LOADERS } from '../codeHighlightGrammars';
import { loadParser } from '../parseMarkdown';

jest.mock('react-native', () => ({
  Platform: { OS: 'web' },
  processColor: (color: unknown) => color,
}));

globalThis.TextEncoder ??= TextEncoder as typeof globalThis.TextEncoder;
const { EnrichedMarkdownText } =
  require('../EnrichedMarkdownText') as typeof import('../EnrichedMarkdownText');

(
  globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }
).IS_REACT_ACT_ENVIRONMENT = true;

const SAMPLES: Record<string, string> = {
  bash: 'echo "hi"',
  c: 'int main(void) { return 0; }',
  css: 'a { color: red; }',
  go: 'func main() {}',
  html: '<a href="x">t</a>',
  java: 'class A {}',
  javascript: 'let a = 1;',
  json: '{"a": 1}',
  markdown: '# Title',
  python: 'def f(): pass',
  rust: 'fn main() {}',
  tsx: 'const a = <div />;',
  typescript: 'let a: number = 1;',
  yaml: 'a: 1',
};

beforeAll(() => loadParser());

it('links and highlights with every bundled grammar', async () => {
  expect(Object.keys(SAMPLES).sort()).toEqual(
    Object.keys(GRAMMAR_LOADERS).sort()
  );
  const container = document.createElement('div');
  const root = createRoot(container);
  const markdown = Object.entries(SAMPLES)
    .map(([language, code]) => `\`\`\`${language}\n${code}\n\`\`\`\n`)
    .join('\n');
  const markdownStyle = {
    codeBlock: { syntaxColors: { punctuation: '#f00' } },
  };
  act(() =>
    root.render(
      <EnrichedMarkdownText markdown={markdown} markdownStyle={markdownStyle} />
    )
  );
  await act(() =>
    Promise.all(Object.keys(SAMPLES).map((id) => prepareHighlighting(id)))
  );

  const colored = Array.from(container.querySelectorAll('pre'), (pre) => [
    pre.getAttribute('aria-label'),
    pre.querySelectorAll('code span').length > 0,
  ]);
  expect(colored).toEqual(
    Object.keys(SAMPLES).map((id) => [`Code block: ${id}`, true])
  );
  act(() => root.unmount());
});
