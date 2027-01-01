/**
 * @jest-environment jsdom
 */
import { readFileSync } from 'fs';
import { join } from 'path';
import { act } from 'react';
import { createRoot, type Root } from 'react-dom/client';
import { TextEncoder } from 'util';
import type { EnrichedMarkdownTextProps } from '../../types/MarkdownTextProps.web';
import { createMarkdownStream } from '../../markdownStream';
import {
  configureCodeHighlight,
  prepareHighlighting,
  SYNTAX_TOKEN_KEYS,
} from '../codeHighlight';
import { loadParser } from '../parseMarkdown';

jest.mock('react-native', () => ({
  Platform: { OS: 'web' },
  processColor: (color: unknown) => color,
}));

// Grammars named here fail their next downloads, or download a broken module.
const mockFailingGrammars = new Map<string, number>();
const mockBrokenGrammars = new Set<string>();
const mockDownloads = new Map<string, number>();
jest.mock('../codeHighlightGrammars', () => {
  const actual = jest.requireActual('../codeHighlightGrammars');
  const { GRAMMAR_LOADERS } = actual;
  return {
    ...actual,
    GRAMMAR_LOADERS: Object.fromEntries(
      Object.entries(GRAMMAR_LOADERS).map(([id, load]) => [
        id,
        () => {
          mockDownloads.set(id, (mockDownloads.get(id) ?? 0) + 1);
          const failures = mockFailingGrammars.get(id) ?? 0;
          if (failures > 0) {
            mockFailingGrammars.set(id, failures - 1);
            return Promise.reject(new Error('chunk failed'));
          }
          if (mockBrokenGrammars.has(id)) {
            return Promise.resolve({ default: btoa('not wasm') });
          }
          return (load as () => Promise<unknown>)();
        },
      ])
    ),
  };
});

// The real highlighter, kept for inspection, whose calls and overlapping grammar
// links are counted and which can be made to abort.
const mockHighlighter = {
  module: null as any,
  aborts: false,
  calls: 0,
  linking: 0,
  mostLinking: 0,
};
jest.mock('react-native-enriched-markdown/web-highlight/highlighter.js', () => {
  const actual = jest.requireActual(
    'react-native-enriched-markdown/web-highlight/highlighter.js'
  );
  return {
    __esModule: true,
    default: async () => {
      const module = await actual.default();
      const highlight = module._highlight;
      module._highlight = (...args: number[]) => {
        mockHighlighter.calls++;
        if (mockHighlighter.aborts) {
          throw new WebAssembly.RuntimeError('Aborted()');
        }
        return highlight(...args);
      };
      const link = module.loadDynamicLibrary;
      module.loadDynamicLibrary = async (...args: unknown[]) => {
        mockHighlighter.mostLinking = Math.max(
          mockHighlighter.mostLinking,
          ++mockHighlighter.linking
        );
        try {
          return await link(...args);
        } finally {
          mockHighlighter.linking--;
        }
      };
      mockHighlighter.module = module;
      return module;
    },
  };
});

globalThis.TextEncoder ??= TextEncoder as typeof globalThis.TextEncoder;
const { EnrichedMarkdownText } =
  require('../EnrichedMarkdownText') as typeof import('../EnrichedMarkdownText');

(
  globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }
).IS_REACT_ACT_ENVIRONMENT = true;

const PYTHON = '```python\ndef greet():\n    return "hi"  # 👋\n```\n';

let container: HTMLDivElement;
let root: Root;

beforeAll(() => loadParser());

beforeEach(() => {
  container = document.createElement('div');
  document.body.appendChild(container);
  root = createRoot(container);
});

afterEach(() => {
  act(() => root.unmount());
  container.remove();
});

function render(props: EnrichedMarkdownTextProps) {
  act(() => root.render(<EnrichedMarkdownText {...props} />));
}

/** Text and color of every colored run. */
function coloredRuns(): [string, string][] {
  return Array.from(container.querySelectorAll('code span')).map((span) => [
    span.textContent ?? '',
    (span as HTMLElement).style.color,
  ]);
}

/** Number of colored runs in each code block. */
const spanCounts = () =>
  Array.from(
    container.querySelectorAll('code'),
    (code) => code.querySelectorAll('span').length
  );

// Waits for the highlighter and the grammar chunk, and for the re-render.
const loaded = (language: string) => act(() => prepareHighlighting(language));
const wait = (ms = 20) =>
  act(() => new Promise((resolve) => setTimeout(resolve, ms)));

async function waitFor(check: () => boolean) {
  for (let i = 0; i < 200 && !check(); i++) await wait();
  expect(check()).toBe(true);
}

it('colors tokens with the default palette, keeping the code text intact', async () => {
  render({ markdown: PYTHON });
  await loaded('python');

  expect(coloredRuns()).toEqual(
    expect.arrayContaining([
      ['def', 'rgb(255, 123, 114)'],
      ['greet', 'rgb(210, 168, 255)'],
      ['"hi"', 'rgb(165, 214, 255)'],
      ['# 👋', 'rgb(139, 148, 158)'],
    ])
  );
  expect(container.querySelector('code')!.textContent).toBe(
    'def greet():\n    return "hi"  # 👋\n'
  );
});

it('frees each grammar binary from the WASM file system once linked', async () => {
  render({ markdown: PYTHON });
  await loaded('python');

  expect(mockHighlighter.module.FS.readdir('/grammars')).toEqual(['.', '..']);
});

it('applies syntaxColors overrides, including operator', async () => {
  render({
    markdown: '```js\nlet a = 1;\n```\n',
    markdownStyle: {
      codeBlock: { syntaxColors: { keyword: '#123456', operator: '#00ff00' } },
    },
  });
  await loaded('js');

  expect(coloredRuns()).toEqual(
    expect.arrayContaining([
      ['let', 'rgb(18, 52, 86)'],
      ['=', 'rgb(0, 255, 0)'],
    ])
  );
});

it('leaves operators, punctuation and variables in the code block color', async () => {
  render({
    markdown: '```js\nlet a = b + 1;\n```\n',
    markdownStyle: { codeBlock: { color: '#24292f' } },
  });
  await loaded('js');

  expect(coloredRuns()).toEqual([
    ['let', 'rgb(255, 123, 114)'],
    ['1', 'rgb(121, 192, 255)'],
  ]);
});

it('colors a local variable as a variable, like native', async () => {
  render({
    markdown: '```js\nfunction load(require) { return require("x"); }\n```\n',
    markdownStyle: {
      codeBlock: { syntaxColors: { variable: '#00ff00', function: '#ff0000' } },
    },
  });
  await loaded('js');

  const requires = coloredRuns().filter(([text]) => text === 'require');
  expect(requires).toEqual([
    ['require', 'rgb(0, 255, 0)'],
    ['require', 'rgb(0, 255, 0)'],
  ]);
});

it('leaves blocks without a known grammar plain', async () => {
  render({
    markdown:
      '```sql\nselect 1;\n```\n\n```\nlet a = 1;\n```\n\n```js\nlet a = 1;\n```\n',
  });
  await loaded('js');

  const [sql, plain, js] = spanCounts();
  expect([sql, plain]).toEqual([0, 0]);
  expect(js).toBeGreaterThan(0);
});

it('orders token types as Markdown::HighlightTokenType', () => {
  const header = readFileSync(
    join(__dirname, '../../../../core/cpp/highlight/CodeBlockHighlighter.hpp'),
    'utf8'
  );
  const body = /enum class HighlightTokenType[^{]*\{([^}]*)\}/.exec(
    header
  )![1]!;
  const names = Array.from(
    body.matchAll(/(\w+) = (\d+)/g),
    ([, name, index]) => {
      const key = name!.charAt(0).toLowerCase() + name!.slice(1);
      return [Number(index), key === 'operator' ? 'operatorColor' : key];
    }
  );

  expect(names).toEqual(SYNTAX_TOKEN_KEYS.map((key, index) => [index, key]));
});

it('starts the grammar load from the mounted block', async () => {
  render({ markdown: '```css\na { color: red; }\n```\n' });

  await waitFor(() => spanCounts()[0]! > 0);
});

it('links grammars one at a time, as Firefox and Safari need', async () => {
  mockHighlighter.mostLinking = 0;
  render({
    markdown:
      '```json\n{ "a": 1 }\n```\n\n```html\n<p>hi</p>\n```\n\n```c\nint a = 1;\n```\n',
  });

  await waitFor(() => spanCounts().every((count) => count > 0));
  expect(mockHighlighter.mostLinking).toBe(1);
});

it('highlights a block again only when its code changes', async () => {
  render({ markdown: `${PYTHON}\n\`\`\`python\nb = 2\n\`\`\`\n` });
  await loaded('python');
  const calls = mockHighlighter.calls;

  render({
    markdown: `${PYTHON}\n\`\`\`python\nb = 2\n\`\`\`\n`,
    markdownStyle: { codeBlock: { color: '#eeeeee' } },
  });
  expect(mockHighlighter.calls).toBe(calls);
  render({ markdown: `${PYTHON}\n\`\`\`python\nb = 3\n\`\`\`\n` });
  expect(mockHighlighter.calls).toBe(calls + 1);
});

it('leaves a streamed code block plain until its fence closes, like native', async () => {
  const stream = createMarkdownStream(
    '```python\na = 1\n```\n\n```python\nx = 2\n'
  );
  render({ stream });
  await loaded('python');
  expect(spanCounts()).toEqual([1, 0]);

  act(() => stream.append('```\n'));
  await wait();
  expect(spanCounts()).toEqual([1, 1]);
});

it('colors an unclosed code block once its stream ends', async () => {
  const stream = createMarkdownStream('```python\nx = 2\n');
  render({ stream });
  await loaded('python');
  expect(spanCounts()).toEqual([0]);

  act(() => stream.end());
  await wait();
  expect(spanCounts()).toEqual([1]);
});

it('loads no grammar for a fence language still streaming in', async () => {
  const stream = createMarkdownStream('```');
  render({ stream });
  for (const chunk of ['java', 'script\n', 'let a = 1;\n']) {
    act(() => stream.append(chunk));
    await wait(60);
  }
  await loaded('javascript');

  expect(mockDownloads.has('java')).toBe(false);
});

it('downloads a failed grammar chunk again for the block waiting on it', async () => {
  mockFailingGrammars.set('go', 1);
  render({ markdown: '```go\nfunc main() {}\n```\n' });

  await waitFor(() => spanCounts()[0]! > 0);
  expect(mockDownloads.get('go')).toBe(2);
});

it('downloads a chunk that failed every retry again when its block changes', async () => {
  await loaded('python');
  mockFailingGrammars.set('yaml', 4);
  jest.useFakeTimers();
  render({ markdown: '```yaml\na: 1\n```\n' });
  await act(() => jest.advanceTimersByTimeAsync(11_000));
  jest.useRealTimers();
  expect(mockDownloads.get('yaml')).toBe(4);

  render({ markdown: '```yaml\na: 2\n```\n' });

  await waitFor(() => spanCounts()[0]! > 0);
  expect(mockDownloads.get('yaml')).toBe(5);
});

it('keeps a grammar that downloaded but does not load plain for good', async () => {
  mockBrokenGrammars.add('rust');
  render({ markdown: '```rust\nfn main() {}\n```\n' });
  await loaded('rust');
  await loaded('rust');

  expect(coloredRuns()).toEqual([]);
  expect(mockDownloads.get('rust')).toBe(1);
});

it('links the next grammar after one fails to link', async () => {
  mockBrokenGrammars.add('markdown');
  render({ markdown: '```markdown\n# a\n```\n\n```ts\nconst a = 1;\n```\n' });

  await waitFor(() => spanCounts()[1]! > 0);
  expect(spanCounts()[0]).toBe(0);
});

it.each([
  ['bash', `echo ${'a'.repeat(50 * 1024)}`],
  ['tsx', Array(2001).fill('a;').join('\n')],
  ['java', '界'.repeat(18000)],
])(
  'downloads no %s grammar for code past the size caps',
  async (language, code) => {
    await loaded('python');
    render({ markdown: `\`\`\`${language}\n${code}\n\`\`\`\n` });
    await wait(60);

    expect(mockDownloads.has(language)).toBe(false);
    expect(spanCounts()).toEqual([0]);
  }
);

it('highlights only the grammars configureCodeHighlight allows', async () => {
  await loaded('python');
  await loaded('js');
  try {
    configureCodeHighlight({ codeHighlightLanguages: ['python'] });
    render({
      markdown: `${PYTHON}\n\`\`\`js\nlet a = 1;\n\`\`\`\n\n\`\`\`tsx\nlet b = 2;\n\`\`\`\n`,
    });
    await wait(60);
    expect(spanCounts().map(Boolean)).toEqual([true, false, false]);
    expect(mockDownloads.has('tsx')).toBe(false);

    act(() => configureCodeHighlight({ enableCodeHighlight: false }));
    expect(spanCounts()).toEqual([0, 0, 0]);
  } finally {
    act(() => configureCodeHighlight({}));
  }
  await waitFor(() => spanCounts().every((count) => count > 0));
});

// Last: the restart downloads every loaded grammar again.
it('restarts the highlighter when a block aborts it, leaving that block plain', async () => {
  render({ markdown: PYTHON });
  await loaded('python');

  prepareHighlighting('bash');
  mockHighlighter.aborts = true;
  render({ markdown: `${PYTHON}\n\`\`\`python\naborts = 1\n\`\`\`\n` });
  mockHighlighter.aborts = false;
  render({
    markdown: `${PYTHON}\n\`\`\`python\naborts = 1\n\`\`\`\n`,
    markdownStyle: { codeBlock: { color: '#eeeeee' } },
  });
  const [colored, aborted] = spanCounts();
  expect(colored).toBeGreaterThan(0);
  expect(aborted).toBe(0);
  expect(container.querySelectorAll('code')[1]!.textContent).toBe(
    'aborts = 1\n'
  );

  render({
    markdown:
      '```python\ny = 2\n```\n\n```python\naborts = 1\nb = 2\n```\n\n```bash\necho "hi"\n```\n',
  });
  await waitFor(() => spanCounts()[0]! > 0 && spanCounts()[2]! > 0);
  expect(spanCounts()[1]).toBe(0);
});
