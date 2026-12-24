/**
 * @jest-environment jsdom
 */
import { act } from 'react';
import { createRoot, type Root } from 'react-dom/client';
import { TextEncoder } from 'util';
import { loadParser } from '../parseMarkdown';
import { registerKaTeX } from '../katex';
import type { LatexErrorEvent } from '../../types/events';

// jsdom has no TextEncoder, which the block collector reads at module load.
globalThis.TextEncoder ??= TextEncoder as typeof globalThis.TextEncoder;
// Not the package entry: it also loads the input, which preloads the parser.
const { EnrichedMarkdownText } =
  require('../EnrichedMarkdownText') as typeof import('../EnrichedMarkdownText');

(
  globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }
).IS_REACT_ACT_ENVIRONMENT = true;

const MESSAGE = 'Undefined control sequence: \\bad';

function parseError(rawMessage: string) {
  return Object.assign(
    new Error(`KaTeX parse error: ${rawMessage} at position 1: \\̲b̲`),
    { name: 'ParseError', rawMessage }
  );
}

// KaTeX before 0.16.8: a ParseError without `rawMessage`.
const LEGACY_MESSAGE =
  'KaTeX parse error: Undefined control sequence: \\legacy at position 1: \\̲l̲';

registerKaTeX({
  renderToString: (expression, options) => {
    if (options?.throwOnError) {
      if (expression.includes('\\bad')) throw parseError(MESSAGE);
      if (expression.includes('\\legacy'))
        throw Object.assign(new Error(LEGACY_MESSAGE), { name: 'ParseError' });
    }
    if (expression.includes('\\broken')) {
      throw new Error(
        'Expected node of type textord, but got node of type mathord'
      );
    }
    if (expression.includes('\\bad') || expression.includes('\\legacy')) {
      return `<span class="fake-katex-error">${expression}</span>`;
    }
    if (expression.includes('\\href')) {
      const { trust } = options ?? {};
      const trusted =
        typeof trust === 'function' ? trust({ command: '\\href' }) : trust;
      if (!trusted)
        return `<span class="fake-katex-refused">${expression}</span>`;
    }
    return `<span class="fake-katex">${expression}</span>`;
  },
});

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

it('reports inline and display failures, and not valid math', () => {
  const errors: LatexErrorEvent[] = [];

  act(() =>
    root.render(
      <EnrichedMarkdownText
        markdown={'Inline $\\bad{x}$ and $x^2$.\n\n$$\\bad{y}$$'}
        onLatexError={(event) => errors.push(event)}
      />
    )
  );

  expect(errors).toEqual([
    { source: '\\bad{x}', message: MESSAGE, displayMode: false },
    { source: '\\bad{y}', message: MESSAGE, displayMode: true },
  ]);
  expect(container.querySelector('.fake-katex-error')?.textContent).toBe(
    '\\bad{x}'
  );
  expect(container.querySelector('.fake-katex')?.textContent).toBe('x^2');
});

it('reports an expression once per instance, across markdown changes', () => {
  const errors: LatexErrorEvent[] = [];
  const onLatexError = (event: LatexErrorEvent) => errors.push(event);
  const render = (markdown: string) =>
    act(() =>
      root.render(
        <EnrichedMarkdownText markdown={markdown} onLatexError={onLatexError} />
      )
    );

  render('A $\\bad{x}$');
  render('A $\\bad{x}$ and $\\bad{x}$ again');
  render('B $\\bad{x}$, now with $$\\bad{x}$$');

  expect(errors.map((e) => [e.source, e.displayMode])).toEqual([
    ['\\bad{x}', false],
    ['\\bad{x}', true],
  ]);

  act(() => root.render(<div key="other" />));
  render('A $\\bad{x}$');
  expect(errors).toHaveLength(3);
});

it('reports a command KaTeX refuses without trust', () => {
  const errors: LatexErrorEvent[] = [];

  act(() =>
    root.render(
      <EnrichedMarkdownText
        markdown={'Go $\\href{https://a.b}{x}$.'}
        onLatexError={(event) => errors.push(event)}
      />
    )
  );

  expect(errors).toEqual([
    {
      source: '\\href{https://a.b}{x}',
      message: 'Untrusted command: \\href',
      displayMode: false,
    },
  ]);
  expect(container.querySelector('.fake-katex-refused')).not.toBeNull();
});

it('shows the source when KaTeX throws more than a ParseError', () => {
  const errors: LatexErrorEvent[] = [];

  act(() =>
    root.render(
      <EnrichedMarkdownText
        markdown={'A $\\broken{x}$ and $\\bad \\broken{x}$.'}
        onLatexError={(event) => errors.push(event)}
      />
    )
  );

  expect(container.textContent).toBe(
    'A $\\broken{x}$ and $\\bad \\broken{x}$.'
  );
  expect(errors).toEqual([
    {
      source: '\\broken{x}',
      message: 'Expected node of type textord, but got node of type mathord',
      displayMode: false,
    },
    { source: '\\bad \\broken{x}', message: MESSAGE, displayMode: false },
  ]);
});

it('reports the full message of a KaTeX without rawMessage', () => {
  const errors: LatexErrorEvent[] = [];

  act(() =>
    root.render(
      <EnrichedMarkdownText
        markdown="A $\legacy$"
        onLatexError={(event) => errors.push(event)}
      />
    )
  );

  expect(errors).toEqual([
    { source: '\\legacy', message: LEGACY_MESSAGE, displayMode: false },
  ]);
});
