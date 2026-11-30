/**
 * @jest-environment jsdom
 */
import { act } from 'react';
import { createRoot, type Root, type TestInstance } from 'test-renderer';
import { TextEncoder } from 'util';
import type { EnrichedMarkdownTextProps } from '../../types/MarkdownTextProps.web';
import { loadParser } from '../parseMarkdown';

globalThis.TextEncoder ??= TextEncoder as typeof globalThis.TextEncoder;
const { EnrichedMarkdownText } =
  require('../EnrichedMarkdownText') as typeof import('../EnrichedMarkdownText');

beforeAll(() => loadParser());

async function renderElements(
  markdown: string,
  markdownStyle: EnrichedMarkdownTextProps['markdownStyle']
): Promise<(type: string) => TestInstance> {
  const root: Root = createRoot();
  await act(async () => {
    await root.render(
      <EnrichedMarkdownText markdown={markdown} markdownStyle={markdownStyle} />
    );
  });
  return (type) => root.container.queryAll((i) => i.type === type)[0]!;
}

it("gives a quote's paragraphs its letter spacing, but not its code blocks or tables", async () => {
  const element = await renderElements(
    '> quoted\n>\n> ```\n> code\n> ```\n>\n> | A |\n> | --- |\n> | 1 |',
    { paragraph: { letterSpacing: 3 }, blockquote: { letterSpacing: 2 } }
  );

  expect(element('blockquote').props.style.letterSpacing).toBe(2);
  expect(element('p').props.style.letterSpacing).toBe(2);
  expect(element('pre').props.style.letterSpacing).toBe('normal');
  expect(element('table').props.style.letterSpacing).toBe('normal');
});
