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
      paragraph: { lineHeight: '1.5rem' },
      h1: { lineHeight: '1.2' },
      blockquote: { lineHeight: '1.6rem' },
      list: { lineHeight: '1.5rem' },
      codeBlock: { lineHeight: '1.4rem' },
      table: { lineHeight: '1.3rem' },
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
      h1: { lineHeight: '2.5rem' },
      list: { lineHeight: '1.5rem' },
    },
  });
  const [headingItem] = find(headingRoot, 'li');
  expect((headingItem!.children[0] as TestInstance).props.style.top).toBe(
    'calc(0px + (2.5rem - 1.5rem) / 2)'
  );

  const codeRoot = await render({
    markdown: '1. ```\n   code\n   ```',
    markdownStyle: {
      codeBlock: { marginTop: 16, lineHeight: '1.4rem' },
      list: { lineHeight: '1.5rem' },
    },
  });
  const [codeItem] = find(codeRoot, 'li');
  expect((codeItem!.children[0] as TestInstance).props.style.top).toBe(
    'calc(49px + (1.4rem - 1.5rem) / 2)'
  );
});

async function markerTop(
  markdown: string,
  markdownStyle: EnrichedMarkdownTextProps['markdownStyle']
) {
  const root = await render({ markdown, markdownStyle });
  const [item] = find(root, 'li');
  return (item!.children[0] as TestInstance).props.style.top;
}

it.each([
  ['1.5', '1.5'],
  ['1.5em', '1.5'],
  ['150%', '1.5'],
])(
  'resolves a %s line height against its own block in a marker top',
  async (lineHeight, factor) => {
    const list = { fontSize: 16, lineHeight: 24 };
    expect(
      await markerTop('1. # Heading', {
        h1: { fontSize: 32, lineHeight },
        list,
      })
    ).toBe(`calc(0px + (${factor} * 32px - 24px) / 2)`);
    expect(
      await markerTop('1. ```\n   code\n   ```', {
        codeBlock: { fontSize: 14, marginTop: 16, lineHeight },
        list,
      })
    ).toMatch(`px + (${factor} * 14px - 24px) / 2)`);
    expect(
      await markerTop('1. # Heading', {
        h1: { fontSize: 32, lineHeight: 40 },
        list: { lineHeight },
      })
    ).toBe(`calc(0px + (40px - ${factor} * 1em) / 2)`);
  }
);

it('sizes blank lines from a string lineHeight', async () => {
  const height = async (lineHeight: number | string) => {
    const root = await render({
      markdown: 'One\n\n\n\nTwo',
      md4cFlags: { preserveBlankLines: true },
      markdownStyle: { paragraph: { fontSize: 20, lineHeight } },
    });
    const spacer = find(root, 'div').find(
      ({ props }) => props.style?.height !== undefined
    );
    return spacer!.props.style.height;
  };
  const lines = ((await height(10)) as number) / 10;
  expect(lines).toBeGreaterThan(0);
  expect(await height('1.5rem')).toBe(`calc(${lines} * (1.5rem))`);
  expect(await height('1.5')).toBe(`calc(${lines} * (1.5 * 20px))`);
});

it('keeps the pill minimum with a string lineHeight', async () => {
  const linkVariants = { '^cite:': { pill: { lineHeight: 40 } } };
  const pill = '[1](cite:1)';
  const style = async (lineHeight: number | string, markdown = pill) => {
    const root = await render({
      markdown,
      markdownStyle: { paragraph: { lineHeight }, linkVariants },
    });
    return find(root, 'p')[0]!.props.style.lineHeight;
  };
  expect(await style('1.5')).toBe('max(1.5 * 1em, 40px)');
  expect(await style('1.5rem')).toBe('max(1.5rem, 40px)');
  expect(await style('1.5rem', 'No pill')).toBe('1.5rem');
  expect(await style(24)).toBe('40px');
  expect(await style(48)).toBe('48px');

  expect(
    await markerTop(`1. # ${pill}`, {
      h1: { lineHeight: '2rem' },
      list: { lineHeight: 24 },
      linkVariants,
    })
  ).toBe('calc(0px + (max(2rem, 40px) - 40px) / 2)');
});
