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

it.each([
  ['a heading in a quote', '> # T', 'h1', { h1: 0, blockquote: 2 }, 0],
  ['a heading in a list', '- # T', 'h1', { h1: 0, list: 2 }, 0],
  ['a list in a quote', '> - T', 'ul', { list: 0, blockquote: 2 }, 0],
  ['a quote in a list', '- > T', 'blockquote', { blockquote: 0, list: 2 }, 0],
  ['a tighter heading', '> # T', 'h1', { h1: -1, blockquote: 2 }, -1],
] as const)(
  '%s keeps its own letter spacing',
  async (_, markdown, type, spacing, expected) => {
    const markdownStyle = Object.fromEntries(
      Object.entries(spacing).map(([block, letterSpacing]) => [
        block,
        { letterSpacing },
      ])
    );
    const element = await renderElements(markdown, markdownStyle);

    expect(element(type).props.style.letterSpacing).toBe(expected);
  }
);
