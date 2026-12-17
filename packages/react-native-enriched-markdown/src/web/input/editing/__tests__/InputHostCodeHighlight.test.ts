/**
 * @jest-environment jsdom
 */
import { TextEncoder } from 'util';
import {
  configureCodeHighlight,
  prepareHighlighting,
} from '../../../codeHighlight';
import { MAX_HIGHLIGHT_LINES } from '../../../codeHighlightGrammars';
import {
  caretAt,
  lastState,
  mount as mountHost,
  selectRangeFocused,
  sendInput,
  typeText,
  type MountedHost,
} from './inputHostKit';

class FakeHighlight extends Set<Range> {}

const highlights = new Map<string, FakeHighlight>();
const mounted: MountedHost[] = [];

function mount(): MountedHost {
  const host = mountHost();
  mounted.push(host);
  return host;
}

async function mountMarkdown(markdown: string): Promise<MountedHost> {
  const host = mount();
  await host.host.setValue(markdown);
  return host;
}

function painted(token: string): string[] {
  return [...(highlights.get(`enrm-code-${token}`) ?? [])]
    .sort((a, b) => a.compareBoundaryPoints(Range.START_TO_START, b))
    .map((range) => range.toString());
}

const paintedCount = () =>
  [...highlights.values()].reduce((count, ranges) => count + ranges.size, 0);

beforeAll(async () => {
  Object.assign(globalThis, { TextEncoder });
  Object.assign(window, {
    CSS: { highlights },
    Highlight: FakeHighlight,
  });
  await prepareHighlighting('js');
  await prepareHighlighting('python');
});

afterEach(() => {
  mounted.splice(0).forEach(({ host, root }) => {
    host.destroy();
    root.remove();
  });
  expect(paintedCount()).toBe(0);
  highlights.clear();
});

describe('setCodeBlockLanguage', () => {
  it('sets the language of the whole block from any of its lines', async () => {
    const { root, host, states } = await mountMarkdown('```\na\nb\nc\n```');
    caretAt(root, 2);
    selectRangeFocused(root, 2, 2);

    host.setCodeBlockLanguage('js');

    expect(host.getMarkdown()).toBe('```js\na\nb\nc\n```');
    expect(lastState(states).codeBlock).toEqual({
      isActive: true,
      language: 'js',
    });
  });

  it('sets every block the selection touches and no other line', async () => {
    const { root, host } = await mountMarkdown(
      '```\na\n```\n\ntext\n\n```py\nb\n```'
    );
    selectRangeFocused(root, 0, host.value.length);

    host.setCodeBlockLanguage('js');

    expect(host.getMarkdown()).toBe('```js\na\n```\n\ntext\n\n```js\nb\n```');
  });

  it('removes the language with an empty string', async () => {
    const { root, host, states } = await mountMarkdown('```js\na\nb\n```');
    selectRangeFocused(root, 0, 0);

    host.setCodeBlockLanguage('');

    expect(host.getMarkdown()).toBe('```\na\nb\n```');
    expect(lastState(states).codeBlock.language).toBe('');
  });

  it('undoes in one step', async () => {
    const { root, host } = await mountMarkdown('```\na\nb\n```');
    selectRangeFocused(root, 0, 0);

    host.setCodeBlockLanguage('js');
    host.undo();

    expect(host.getMarkdown()).toBe('```\na\nb\n```');
  });

  it('changes nothing outside a code block', async () => {
    const { root, host, markdowns, histories } = await mountMarkdown('text');
    selectRangeFocused(root, 1, 1);
    const emitted = [markdowns.length, histories.length];

    host.setCodeBlockLanguage('js');

    expect(host.getMarkdown()).toBe('text');
    expect([markdowns.length, histories.length]).toEqual(emitted);
  });

  it('keeps the language when the first line of the block is deleted', async () => {
    const { root, host, states } = await mountMarkdown('```js\na\nb\n```');
    selectRangeFocused(root, 0, 2);
    sendInput(root, 'deleteContentBackward');

    expect(host.getMarkdown()).toBe('```js\nb\n```');
    expect(lastState(states).codeBlock.language).toBe('js');
  });
});

describe('code tokens', () => {
  it('colors a block without changing its DOM', async () => {
    const { root } = await mountMarkdown('```js\nconst a = "b";\n```');

    expect(painted('keyword')).toEqual(['const']);
    expect(painted('string')).toEqual(['"b"']);
    expect(root.querySelectorAll('[data-block="code-block"] *')).toHaveLength(
      1
    );
  });

  it('colors a token that spans lines on each of them', async () => {
    await mountMarkdown('```js\n/* a\n\nb */ let c;\n```');

    expect(painted('comment')).toEqual(['/* a', 'b */']);
    expect(painted('keyword')).toEqual(['let']);
  });

  it('follows typing that changes the kind of later lines', async () => {
    const { root } = await mountMarkdown('```js\n/ a\nlet b; */\n```');
    expect(painted('keyword')).toEqual(['let']);

    caretAt(root, 1);
    typeText(root, '*');

    expect(painted('keyword')).toEqual([]);
    expect(painted('comment')).toEqual(['/* a', 'let b; */']);
  });

  it('keeps the ranges an edit did not touch', async () => {
    const { root } = await mountMarkdown('```js\nlet a;\nlet b;\n```');
    const before = [...highlights.get('enrm-code-keyword')!];

    caretAt(root, 13);
    typeText(root, ' ');

    expect([...highlights.get('enrm-code-keyword')!]).toEqual(before);
    expect(
      [...highlights.get('enrm-code-keyword')!].every((r) => before.includes(r))
    ).toBe(true);
  });

  it('repaints for another language and clears without one', async () => {
    const { root, host } = await mountMarkdown('```js\ndef a(): pass\n```');
    selectRangeFocused(root, 0, 0);
    expect(painted('keyword')).not.toContain('def');

    host.setCodeBlockLanguage('python');
    expect(painted('keyword')).toEqual(['def', 'pass']);

    host.setCodeBlockLanguage('nope');
    expect(paintedCount()).toBe(0);
  });

  it('clears the lines that leave the block', async () => {
    const { root, host } = await mountMarkdown('```js\nlet a;\n```');
    selectRangeFocused(root, 0, 0);

    host.toggleCodeBlock();

    expect(paintedCount()).toBe(0);
  });

  it('colors a block once its grammar loads', async () => {
    await mountMarkdown('```rust\nfn main() {}\n```');
    expect(paintedCount()).toBe(0);

    await prepareHighlighting('rust');

    expect(painted('keyword')).toEqual(['fn']);
  });

  it('follows configureCodeHighlight', async () => {
    await mountMarkdown('```js\nlet a;\n```\n\n```python\npass\n```');
    try {
      configureCodeHighlight({ codeHighlightLanguages: ['python'] });
      expect(painted('keyword')).toEqual(['pass']);

      configureCodeHighlight({ enableCodeHighlight: false });
      expect(paintedCount()).toBe(0);
    } finally {
      configureCodeHighlight({});
    }
    expect(painted('keyword')).toEqual(['let', 'pass']);
  });

  it('leaves code past the line cap plain', async () => {
    const lines = Array.from(
      { length: MAX_HIGHLIGHT_LINES + 1 },
      () => 'let a;'
    );
    await mountMarkdown(`\`\`\`js\n${lines.join('\n')}\n\`\`\``);

    expect(paintedCount()).toBe(0);
  });

  it('releases its ranges while detached and paints them again', async () => {
    const { host } = await mountMarkdown('```js\nlet a;\n```');

    host.detach();
    expect(paintedCount()).toBe(0);

    host.attach();
    expect(painted('keyword')).toEqual(['let']);
  });

  it('shares the highlights between inputs', async () => {
    const first = await mountMarkdown('```js\nlet a;\n```');
    await mountMarkdown('```js\nconst b = 1;\n```');
    expect(painted('keyword').sort()).toEqual(['const', 'let']);

    first.host.destroy();

    expect(painted('keyword')).toEqual(['const']);
  });

  it('colors a run on both sides of an offset shift', async () => {
    const { root } = await mountMarkdown('```js\nlet a = 1;\n```');

    caretAt(root, 0);
    typeText(root, '  ');

    expect(painted('keyword')).toEqual(['let']);
    expect(painted('number')).toEqual(['1']);
  });
});
