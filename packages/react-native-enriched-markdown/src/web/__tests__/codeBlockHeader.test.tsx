/**
 * @jest-environment jsdom
 */
import { act } from 'react';
import { createRoot, type Root, type TestInstance } from 'test-renderer';
import { TextEncoder } from 'util';
import type { EnrichedMarkdownTextProps } from '../../types/MarkdownTextProps.web';
import { createMarkdownStream } from '../../markdownStream';
import { loadParser } from '../parseMarkdown';
import { COPIED_ICON_PATH, COPY_ICON_PATH } from '../renderers/codeBlockIcons';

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

const STYLE = {
  codeBlock: {
    fontSize: 20,
    color: 'rgb(1, 2, 3)',
    backgroundColor: 'rgb(4, 5, 6)',
    borderColor: 'rgb(7, 8, 9)',
    borderWidth: 2,
    borderRadius: 10,
    padding: 12,
    marginTop: 3,
    marginBottom: 5,
  },
};

function headerOf(root: Root): TestInstance {
  const [pre] = find(root, 'pre');
  return pre!.parent!.children[0] as TestInstance;
}

function headerButtons(root: Root, copy: boolean): TestInstance[] {
  return find(root, 'button').filter(
    (button) => (button.props['aria-label'] === 'Copy') === copy
  );
}

function copyButton(root: Root): TestInstance {
  return headerButtons(root, true)[0]!;
}

function wrapButton(root: Root): TestInstance {
  return headerButtons(root, false)[0]!;
}

function copyIconPath(root: Root): unknown {
  const [svg] = copyButton(root).children as TestInstance[];
  return (svg!.children[0] as TestInstance).props.d;
}

function mockClipboard(clipboard: unknown) {
  Object.defineProperty(navigator, 'clipboard', {
    configurable: true,
    value: clipboard,
  });
}

it('draws the box around a header, a divider and the code', async () => {
  const root = await render({
    markdown: '```\ncode\n```\n\nafter',
    markdownStyle: STYLE,
  });

  const [pre] = find(root, 'pre');
  const box = pre!.parent!;
  expect(box.props.style).toEqual({
    backgroundColor: 'rgb(4, 5, 6)',
    border: '2px solid rgb(7, 8, 9)',
    borderRadius: 10,
    marginTop: 3,
    marginBottom: 5,
    minWidth: 0,
  });

  const [header, divider, code] = box.children as TestInstance[];
  expect(box.children).toHaveLength(3);
  expect(header!.props.style).toMatchObject({
    height: 12 + 21 + 7,
    paddingLeft: 12,
    paddingRight: 12,
    paddingBottom: 2,
  });
  expect(divider!.props.style).toMatchObject({
    backgroundColor: 'rgb(1, 2, 3)',
  });
  expect(code).toBe(pre);
  expect(pre!.props.style).toMatchObject({
    padding: 12,
    paddingTop: 7,
    borderBottomLeftRadius: 8,
    borderBottomRightRadius: 8,
  });
  expect(pre!.props.style).not.toHaveProperty('backgroundColor');
});

it('keeps the language name out of the direction its quote takes', async () => {
  const root = await render({
    markdown: '> ```js\n> code\n> ```\n>\n> مرحبا بالعالم',
  });

  const [quote] = find(root, 'blockquote');
  const [pre] = find(root, 'pre');
  expect(quote!.props.dir).toBe('auto');
  expect(pre!.parent!.props.dir).toBe('ltr');
  expect(pre!.props.dir).toBeUndefined();
});

it('lays the language name and the buttons out in the header', async () => {
  const root = await render({
    markdown: '```ts\ncode\n```',
    markdownStyle: STYLE,
  });

  const [language, group] = headerOf(root).children as TestInstance[];
  expect(headerOf(root).children).toHaveLength(2);
  expect(language!.children).toEqual(['TypeScript']);
  expect(language!.props['aria-hidden']).toBe('true');
  expect(language!.props.style).toMatchObject({
    fontSize: 17,
    lineHeight: '21px',
    color: 'rgb(1, 2, 3)',
  });
  expect(group!.props.style).toMatchObject({ marginRight: (22 - 35) / 2 });

  const buttons = group!.children as TestInstance[];
  expect(buttons.map((button) => button.props['aria-label'])).toEqual([
    'Wrap lines',
    'Copy',
  ]);
  for (const button of buttons) {
    expect(button.type).toBe('button');
    expect(button.props.type).toBe('button');
    expect(button.props.style).toMatchObject({
      width: 2 + 12 + 21,
      height: 2 + 12 + 21,
      color: 'rgb(1, 2, 3)',
    });
  }

  const icon = {
    viewBox: '0 0 24 24',
    strokeWidth: 1.2,
    style: { width: 22, height: 22, opacity: 0.6 },
  };
  const [wrapIcon, copyIcon] = buttons.map(
    (button) => button.children[0] as TestInstance
  );
  expect(wrapIcon!.props).toMatchObject({ ...icon, strokeLinecap: 'round' });
  expect(copyIcon!.props).toMatchObject({ ...icon, strokeLinecap: undefined });
});

it('leaves the language name out of a block that has none', async () => {
  const root = await render({ markdown: '    code' });

  expect(headerOf(root).children).toHaveLength(1);
  expect(headerButtons(root, true)).toHaveLength(1);
});

it('copies and reports each block without its trailing newlines', async () => {
  const writeText = jest.fn().mockResolvedValue(undefined);
  mockClipboard({ writeText });
  const onCopyPress = jest.fn();
  const root = await render({
    markdown: '```ts\nlet a;\n\nlet b;\n\n```\n\n    indented\n\n```\n```',
    onCopyPress,
  });
  expect(headerButtons(root, true)).toHaveLength(3);

  for (const button of headerButtons(root, true)) {
    await act(async () => button.props.onClick());
  }

  expect(writeText.mock.calls).toEqual([['let a;\n\nlet b;'], ['indented']]);
  expect(onCopyPress.mock.calls).toEqual([
    [{ code: 'let a;\n\nlet b;', language: 'ts' }],
    [{ code: 'indented', language: '' }],
  ]);
});

it('reports the copy when the clipboard is missing or refuses', async () => {
  const onCopyPress = jest.fn();
  const root = await render({ markdown: '```\ncode\n```', onCopyPress });

  mockClipboard(undefined);
  expect(() => copyButton(root).props.onClick()).not.toThrow();
  expect(copyIconPath(root)).toBe(COPY_ICON_PATH);

  const writeText = jest.fn().mockRejectedValue(new Error('denied'));
  mockClipboard({ writeText });
  await act(async () => copyButton(root).props.onClick());

  expect(writeText).toHaveBeenCalledWith('code');
  expect(copyIconPath(root)).toBe(COPY_ICON_PATH);
  expect(onCopyPress.mock.calls).toEqual([
    [{ code: 'code', language: '' }],
    [{ code: 'code', language: '' }],
  ]);
});

describe('copy checkmark', () => {
  beforeEach(() => {
    jest.useFakeTimers();
    mockClipboard({ writeText: jest.fn().mockResolvedValue(undefined) });
  });
  afterEach(() => jest.useRealTimers());

  const copy = (root: Root) =>
    act(async () => copyButton(root).props.onClick());
  const wait = (ms: number) => act(async () => jest.advanceTimersByTime(ms));

  it('shows for 1.5 seconds after the last copy', async () => {
    const root = await render({ markdown: '```\ncode\n```' });
    expect(copyIconPath(root)).toBe(COPY_ICON_PATH);

    await copy(root);
    expect(copyIconPath(root)).toBe(COPIED_ICON_PATH);
    await wait(1000);
    await copy(root);
    await wait(1499);
    expect(copyIconPath(root)).toBe(COPIED_ICON_PATH);
    await wait(1);
    expect(copyIconPath(root)).toBe(COPY_ICON_PATH);
  });

  it.each([
    ['code', '```js\nother\n```'],
    ['language', '```ts\ncode\n```'],
  ])('goes away when the %s changes', async (_name, markdown) => {
    const root = await render({ markdown: '```js\ncode\n```' });
    await copy(root);
    expect(copyIconPath(root)).toBe(COPIED_ICON_PATH);

    await act(async () => {
      await root.render(<EnrichedMarkdownText markdown={markdown} />);
    });
    expect(copyIconPath(root)).toBe(COPY_ICON_PATH);

    await act(async () => {
      await root.render(<EnrichedMarkdownText markdown={'```js\ncode\n```'} />);
    });
    expect(copyIconPath(root)).toBe(COPY_ICON_PATH);
  });
});

it('keeps the code block props off the root element', async () => {
  const root = await render({
    markdown: 'text',
    onCopyPress: jest.fn(),
    enableCodeBlockWrapToggle: false,
    accessibilityLabels: { codeBlock: { wrap: 'Zawijaj wiersze' } },
  });

  const [element] = root.container.children as TestInstance[];
  expect(element!.props).not.toHaveProperty('onCopyPress');
  expect(element!.props).not.toHaveProperty('enableCodeBlockWrapToggle');
  expect(element!.props).not.toHaveProperty('accessibilityLabels');
});

it.each([
  ['wrap', wrapButton, copyButton],
  ['copy', copyButton, wrapButton],
])(
  'dims the %s button while it is pressed and fades it back',
  async (_name, button, other) => {
    const root = await render({ markdown: '```\ncode\n```' });
    const pressedStyle = { opacity: 0.2, transition: 'none' };
    const restStyle = { transition: 'opacity 0.4s ease-out' };
    const expectRest = (target: TestInstance) => {
      expect(target.props.style).toMatchObject(restStyle);
      expect(target.props.style).not.toHaveProperty('opacity');
    };
    expectRest(button(root));

    for (const release of [
      'onPointerUp',
      'onPointerLeave',
      'onPointerCancel',
      'onBlur',
    ]) {
      act(() => button(root).props.onPointerDown());
      expect(button(root).props.style).toMatchObject(pressedStyle);
      expectRest(other(root));
      act(() => button(root).props[release]());
      expectRest(button(root));
    }

    for (const key of ['Enter', ' ']) {
      act(() => button(root).props.onKeyDown({ key }));
      expect(button(root).props.style).toMatchObject(pressedStyle);
      act(() => button(root).props.onKeyUp());
      expectRest(button(root));
    }

    act(() => button(root).props.onKeyDown({ key: 'Tab' }));
    expectRest(button(root));
  }
);

it('holds copying back until a streamed code block closes', async () => {
  const stream = createMarkdownStream('```js\ncode\n');
  const root = await render({ stream });

  expect(copyButton(root).props.disabled).toBe(true);
  expect(copyButton(root).props.style).toMatchObject({
    cursor: 'default',
    opacity: 0.5,
  });
  expect(wrapButton(root).props.disabled).toBe(false);
  expect(wrapButton(root).props.style).not.toHaveProperty('opacity');

  await act(async () => {
    stream.append('```\n\nafter');
    await new Promise((resolve) => setTimeout(resolve, 60));
  });
  expect(copyButton(root).props.disabled).toBe(false);
  expect(copyButton(root).props.style).toMatchObject({ cursor: 'pointer' });
  expect(copyButton(root).props.style).not.toHaveProperty('opacity');
});

it('keeps the press on the code, outside the header', async () => {
  const onCodeBlockPress = jest.fn();
  const root = await render({
    markdown: '```js\ncode\n```',
    onCodeBlockPress,
  });
  const pre = () => find(root, 'pre')[0]!;
  expect(pre().props.role).toBe('button');
  expect(headerOf(root).props.onClick).toBeUndefined();

  act(() => wrapButton(root).props.onClick());
  expect(pre().props.style).toMatchObject({
    whiteSpace: 'pre-wrap',
    overflowWrap: 'anywhere',
    cursor: 'pointer',
  });
  expect(onCodeBlockPress).not.toHaveBeenCalled();

  act(() => pre().props.onClick());
  expect(onCodeBlockPress).toHaveBeenCalledWith({
    code: 'code',
    language: 'js',
  });
});

it('gives a replaced code block no header', async () => {
  const root = await render({
    markdown: '```\ncode\n```',
    renderers: { code: () => <section /> },
  });

  expect(find(root, 'pre')).toHaveLength(0);
  const [section] = find(root, 'section');
  expect(section!.parent!.children).toHaveLength(1);
});
