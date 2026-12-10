/**
 * @jest-environment jsdom
 */
import { act } from 'react';
import { createRoot, type Root } from 'react-dom/client';
import { TextEncoder } from 'util';
import { createMarkdownStream } from '../../markdownStream';
import {
  loadParser,
  parseMarkdownSync,
  parseStreamingMarkdownSync,
} from '../parseMarkdown';
import type { ASTNode } from '../types';

globalThis.TextEncoder ??= TextEncoder as typeof globalThis.TextEncoder;
const { EnrichedMarkdownText } =
  require('../EnrichedMarkdownText') as typeof import('../EnrichedMarkdownText');
const { collectBlocks } =
  require('../blockSlots') as typeof import('../blockSlots');

(
  globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }
).IS_REACT_ACT_ENVIRONMENT = true;

function types(node: ASTNode): string[] {
  return [node.type, ...(node.children ?? []).flatMap(types)];
}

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

describe('parseStreamingMarkdownSync', () => {
  it('closes the syntax still open at the end', () => {
    expect(types(parseMarkdownSync('Hello **wor'))).not.toContain('Strong');
    const { ast } = parseStreamingMarkdownSync('Hello **wor');
    expect(types(ast)).toContain('Strong');
  });

  it('reads the parser flags', () => {
    const { ast } = parseStreamingMarkdownSync('Say ==hi', { highlight: true });
    expect(types(ast)).toContain('Highlight');
  });

  it('holds back a table still arriving in hidden mode', () => {
    const table = 'Intro\n\n| a | b |\n| --- | --- |\n| 1 | 2 |';
    expect(types(parseStreamingMarkdownSync(table).ast)).toContain('Table');
    expect(
      types(parseStreamingMarkdownSync(table, {}, { tableMode: 'hidden' }).ast)
    ).not.toContain('Table');
  });

  it('reports a code fence that has not closed', () => {
    expect(
      parseStreamingMarkdownSync('Text\n\n```js\nconst a = 1')
        .endsInsideOpenCodeFence
    ).toBe(true);
    expect(
      parseStreamingMarkdownSync('```js\nconst a = 1\n```')
        .endsInsideOpenCodeFence
    ).toBe(false);
    expect(
      types(
        parseStreamingMarkdownSync(
          'Text\n\n```js\nconst a = 1',
          {},
          { codeBlockMode: 'hidden' }
        ).ast
      )
    ).not.toContain('CodeBlock');
  });

  it('marks the open code block incomplete for renderers', () => {
    const { ast, endsInsideOpenCodeFence } = parseStreamingMarkdownSync(
      '```py\nprint(1)\n```\n\n```js\nconst a = 1'
    );
    const { blocks } = collectBlocks(ast, endsInsideOpenCodeFence);
    expect(
      blocks.map((block) => block.kind === 'code' && block.isComplete)
    ).toEqual([true, false]);
  });
});

describe('EnrichedMarkdownText', () => {
  it('repairs the end only while streaming', () => {
    act(() => root.render(<EnrichedMarkdownText markdown="Hello **wor" />));
    expect(container.textContent).toBe('Hello **wor');
    expect(container.querySelector('strong')).toBeNull();

    act(() =>
      root.render(<EnrichedMarkdownText markdown="Hello **wor" streaming />)
    );
    expect(container.textContent).toBe('Hello wor');
    expect(container.querySelector('strong')?.textContent).toBe('wor');
  });

  it('applies the block modes from streamingConfig', () => {
    const markdown = 'Intro\n\n```js\nconst a = 1';
    act(() =>
      root.render(
        <EnrichedMarkdownText
          markdown={markdown}
          streaming
          streamingConfig={{ codeBlockMode: 'hidden' }}
        />
      )
    );
    expect(container.querySelector('pre')).toBeNull();
    expect(container.textContent).toBe('Intro');
  });

  it('passes isComplete to a code renderer as the fence closes', () => {
    const seen: boolean[] = [];
    const renderers = {
      code: (block: { isComplete: boolean }) => {
        seen.push(block.isComplete);
        return <span />;
      },
    };
    act(() =>
      root.render(
        <EnrichedMarkdownText
          markdown={'```js\nconst a = 1'}
          streaming
          renderers={renderers}
        />
      )
    );
    act(() =>
      root.render(
        <EnrichedMarkdownText
          markdown={'```js\nconst a = 1\n```'}
          streaming
          renderers={renderers}
        />
      )
    );
    expect(seen[0]).toBe(false);
    expect(seen[seen.length - 1]).toBe(true);
  });

  it('streams a stream until it ends, unless streaming says otherwise', async () => {
    const stream = createMarkdownStream('Hello **wor');
    act(() => root.render(<EnrichedMarkdownText stream={stream} />));
    expect(container.querySelector('strong')?.textContent).toBe('wor');

    act(() =>
      root.render(<EnrichedMarkdownText stream={stream} streaming={false} />)
    );
    expect(container.textContent).toBe('Hello **wor');

    act(() => root.render(<EnrichedMarkdownText stream={stream} />));
    await act(async () => {
      stream.end();
      await new Promise((resolve) => setTimeout(resolve, 50));
    });
    expect(container.textContent).toBe('Hello **wor');
    stream.dispose();
  });
});
