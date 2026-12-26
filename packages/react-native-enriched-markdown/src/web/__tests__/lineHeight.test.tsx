/**
 * @jest-environment jsdom
 */
import { act } from 'react';
import { createRoot, type Root, type TestInstance } from 'test-renderer';
import { TextEncoder } from 'util';
import type { EnrichedMarkdownTextProps } from '../../types/MarkdownTextProps.web';
import { loadParser } from '../parseMarkdown';

jest.mock('react-native', () => ({
  Platform: { OS: 'web' },
  processColor: (color: unknown) => color,
}));

globalThis.TextEncoder ??= TextEncoder as typeof globalThis.TextEncoder;
const { EnrichedMarkdownText } =
  require('../EnrichedMarkdownText') as typeof import('../EnrichedMarkdownText');

beforeAll(() => loadParser());

async function render(props: EnrichedMarkdownTextProps): Promise<Root> {
  const root = createRoot();
  await act(async () => {
    await root.render(<EnrichedMarkdownText {...props} />);
  });
  return root;
}

function find(root: Root, type: string): TestInstance[] {
  return root.container.queryAll((instance) => instance.type === type);
}

it('passes string lineHeight through as given and appends px to numbers', async () => {
  const root = await render({
    markdown: [
      'Paragraph',
      '',
      '# Heading',
      '',
      '> Quote',
      '',
      '- Item',
      '',
      '```',
      'code',
      '```',
      '',
      '| A |',
      '| - |',
      '| 1 |',
    ].join('\n'),
    markdownStyle: {
      paragraph: { lineHeight: '1.5rem' as unknown as number },
      h1: { lineHeight: '1.2' as unknown as number },
      blockquote: { lineHeight: '1.6rem' as unknown as number },
      list: { lineHeight: '1.5rem' as unknown as number },
      codeBlock: { lineHeight: '1.4rem' as unknown as number },
      table: { lineHeight: '1.3rem' as unknown as number },
    },
  });

  expect(find(root, 'p')[0]!.props.style.lineHeight).toBe('1.5rem');
  expect(find(root, 'h1')[0]!.props.style.lineHeight).toBe('1.2');
  expect(find(root, 'blockquote')[0]!.props.style.lineHeight).toBe('1.6rem');
  expect(find(root, 'ul')[0]!.props.style.lineHeight).toBe('1.5rem');
  expect(find(root, 'pre')[0]!.props.style.lineHeight).toBe('1.4rem');
  expect(find(root, 'table')[0]!.props.style.lineHeight).toBe('1.3rem');

  const numeric = await render({
    markdown: 'Paragraph',
    markdownStyle: { paragraph: { lineHeight: 24 } },
  });
  expect(find(numeric, 'p')[0]!.props.style.lineHeight).toBe('24px');
});

it('uses calc() for leading heading and code block marker top when lineHeight is a string', async () => {
  const headingRoot = await render({
    markdown: '1. # Heading',
    markdownStyle: {
      h1: { lineHeight: '2.5rem' as unknown as number },
      list: { lineHeight: '1.5rem' as unknown as number },
    },
  });
  const [headingItem] = find(headingRoot, 'li');
  expect((headingItem!.children[0] as TestInstance).props.style.top).toBe(
    'calc((2.5rem - 1.5rem) / 2)'
  );

  const codeRoot = await render({
    markdown: '1. ```\n   code\n   ```',
    markdownStyle: {
      codeBlock: { marginTop: 16, lineHeight: '1.4rem' as unknown as number },
      list: { lineHeight: '1.5rem' as unknown as number },
    },
  });
  const [codeItem] = find(codeRoot, 'li');
  expect((codeItem!.children[0] as TestInstance).props.style.top).toBe(
    'calc(49px + (1.4rem - 1.5rem) / 2)'
  );
});
