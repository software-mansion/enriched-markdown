/**
 * @jest-environment jsdom
 */
import { act } from 'react';
import { createRoot, type Root } from 'react-dom/client';
import { TextEncoder } from 'util';
import { loadParser } from '../parseMarkdown';
import type { EnrichedMarkdownTextProps } from '../../types/MarkdownTextProps.web';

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
  return Array.from(container.querySelectorAll('a'));
}

it('keeps the default rel when linkRel is omitted', () => {
  const [link] = render({ markdown: '[a](https://example.com)' });
  expect(link!.getAttribute('rel')).toBe('noopener noreferrer');
});

it('appends string linkRel tokens to the default rel', () => {
  const [link] = render({
    markdown: '[a](https://example.com)',
    linkRel: 'ugc nofollow',
  });
  expect(link!.getAttribute('rel')).toBe('noopener noreferrer ugc nofollow');
});

it('resolves function linkRel per URL', () => {
  const links = render({
    markdown:
      '[internal](https://example.org/docs) and [external](https://other.com/post)',
    linkRel: (url) =>
      url.startsWith('https://example.org/') ? undefined : 'ugc nofollow',
  });
  expect(links[0]!.getAttribute('rel')).toBe('noopener noreferrer');
  expect(links[1]!.getAttribute('rel')).toBe(
    'noopener noreferrer ugc nofollow'
  );
});

it('deduplicates tokens and ignores extra whitespace', () => {
  const [link] = render({
    markdown: '[a](https://example.com)',
    linkRel: '  noopener   ugc   NOFOLLOW  ugc  ',
  });
  expect(link!.getAttribute('rel')).toBe('noopener noreferrer ugc NOFOLLOW');
});

it('applies linkRel to link pills as well', () => {
  const [link] = render({
    markdown: '[a](https://example.com)',
    markdownStyle: {
      linkVariants: {
        '^https://example\\.com': { pill: { label: 'source' } },
      },
    },
    linkRel: 'ugc',
  });
  expect(link!.textContent).toBe('source');
  expect(link!.getAttribute('rel')).toBe('noopener noreferrer ugc');
});
