/**
 * @jest-environment jsdom
 */
import { act } from 'react';
import { createRoot, type Root, type TestInstance } from 'test-renderer';
import { TextEncoder } from 'util';
import type { EnrichedMarkdownTextProps } from '../../types/MarkdownTextProps.web';
import { createMarkdownStream } from '../../markdownStream';
import { loadParser } from '../parseMarkdown';

jest.mock('react-native', () => ({
  Platform: { OS: 'web' },
  processColor: (color: unknown) => color,
}));

globalThis.TextEncoder ??= TextEncoder as typeof globalThis.TextEncoder;
const { EnrichedMarkdownText } =
  require('../EnrichedMarkdownText') as typeof import('../EnrichedMarkdownText');

beforeAll(() => loadParser());

async function update(root: Root, props: EnrichedMarkdownTextProps) {
  await act(async () => {
    await root.render(<EnrichedMarkdownText {...props} />);
  });
}

async function render(props: EnrichedMarkdownTextProps): Promise<Root> {
  const root = createRoot();
  await update(root, props);
  return root;
}

function find(root: Root, type: string): TestInstance[] {
  return root.container.queryAll((instance) => instance.type === type);
}

function wrapButtons(root: Root): TestInstance[] {
  return find(root, 'button').filter(
    (button) => button.props['aria-label'] !== 'Copy'
  );
}

function wrapped(root: Root): boolean[] {
  return find(root, 'pre').map(
    (pre) => pre.props.style.whiteSpace === 'pre-wrap'
  );
}

function toggle(root: Root, index: number) {
  act(() => wrapButtons(root)[index]!.props.onClick());
}

const FIRST = '```\nfirst\n```\n';
const SECOND = '\n```\nsecond\n```\n';

it('keeps the wrapped blocks while the markdown grows', async () => {
  const root = await render({ markdown: FIRST + SECOND });
  toggle(root, 1);
  expect(wrapped(root)).toEqual([false, true]);

  await update(root, { markdown: `${FIRST}${SECOND}\nmore` });
  expect(wrapped(root)).toEqual([false, true]);

  await update(root, { markdown: `${FIRST}${SECOND}\nmore text\n\n    third` });
  expect(wrapped(root)).toEqual([false, true, false]);
  expect(wrapButtons(root)[1]!.props['aria-label']).toBe('Disable line wrap');
});

it('unwraps every block when an earlier line changes', async () => {
  const root = await render({ markdown: FIRST + SECOND });
  toggle(root, 0);
  toggle(root, 1);
  expect(wrapped(root)).toEqual([true, true]);

  await update(root, { markdown: `intro\n\n${FIRST}${SECOND}` });
  expect(wrapped(root)).toEqual([false, false]);
  expect(wrapButtons(root)[0]!.props['aria-label']).toBe('Wrap lines');

  await update(root, { markdown: FIRST + SECOND });
  expect(wrapped(root)).toEqual([false, false]);
});

it('keeps the wrapped blocks when a ticked task is written back', async () => {
  const withTask = (task: string) => `${task}\n\n${FIRST}${SECOND}`;
  const root = await render({ markdown: withTask('- [ ] task') });
  toggle(root, 1);

  await act(async () => find(root, 'input')[0]!.props.onChange());
  await update(root, { markdown: withTask('- [x] task') });
  expect(find(root, 'input')[0]!.props.checked).toBe(true);
  expect(wrapped(root)).toEqual([false, true]);

  await update(root, { markdown: withTask('- [ ] task') });
  expect(wrapped(root)).toEqual([false, true]);

  await update(root, { markdown: withTask('- [x] other task') });
  expect(wrapped(root)).toEqual([false, false]);
});

it('compares each markdown with the one before it', async () => {
  const root = await render({ markdown: FIRST });
  toggle(root, 0);

  await update(root, { markdown: `${FIRST}\none\ntwo` });
  expect(wrapped(root)).toEqual([true]);

  await update(root, { markdown: `${FIRST}\nother` });
  expect(wrapped(root)).toEqual([false]);
});

it('keeps the wrapped blocks while a stream appends', async () => {
  const stream = createMarkdownStream('```js\nlet a;\n');
  const root = await render({
    stream,
    streamingConfig: { animation: 'none' },
  });
  toggle(root, 0);
  expect(wrapped(root)).toEqual([true]);

  await act(async () => {
    stream.append('let b;\n```\n\nafter\n\n```\nnext\n```\n');
    await new Promise((resolve) => setTimeout(resolve, 60));
  });
  expect(wrapped(root)).toEqual([true, false]);
});

it('counts the blocks in document order across nesting', async () => {
  const markdown = `${FIRST}\n> \`\`\`\n> quoted\n> \`\`\`\n\n- item\n\n  \`\`\`\n  listed\n  \`\`\`\n${SECOND}`;
  const root = await render({ markdown });
  expect(wrapped(root)).toEqual([false, false, false, false]);

  toggle(root, 1);
  toggle(root, 3);
  expect(wrapped(root)).toEqual([false, true, false, true]);

  await update(root, { markdown: `${markdown}\ntail` });
  expect(wrapped(root)).toEqual([false, true, false, true]);

  toggle(root, 1);
  expect(wrapped(root)).toEqual([false, false, false, true]);
});

it('hides the toggle and unwraps when it is turned off', async () => {
  const markdown = FIRST + SECOND;
  const root = await render({ markdown });
  toggle(root, 0);
  expect(wrapped(root)).toEqual([true, false]);

  await update(root, { markdown, enableCodeBlockWrapToggle: false });
  expect(wrapButtons(root)).toHaveLength(0);
  expect(find(root, 'button')).toHaveLength(2);
  expect(wrapped(root)).toEqual([false, false]);

  await update(root, { markdown, enableCodeBlockWrapToggle: true });
  expect(wrapButtons(root)).toHaveLength(2);
  expect(wrapped(root)).toEqual([false, false]);
});

it('shows a wrapped block with wrapped lines and a full colour icon', async () => {
  const onCopyPress = jest.fn();
  const root = await render({ markdown: FIRST + SECOND, onCopyPress });
  const preStyles = () => find(root, 'pre').map((pre) => pre.props.style);
  const iconStyle = () =>
    (wrapButtons(root)[0]!.children[0] as TestInstance).props.style;
  expect(iconStyle()).toHaveProperty('opacity', 0.6);

  toggle(root, 0);

  expect(preStyles()[0]).toEqual({
    ...preStyles()[1],
    whiteSpace: 'pre-wrap',
    overflowWrap: 'anywhere',
  });
  expect(iconStyle()).not.toHaveProperty('opacity');
  expect(onCopyPress).not.toHaveBeenCalled();
});

function wrapLabels(root: Root): string[] {
  return wrapButtons(root).map((button) => button.props['aria-label']);
}

it('labels the toggle with accessibilityLabels.codeBlock', async () => {
  const markdown = FIRST + SECOND;
  const root = await render({
    markdown,
    accessibilityLabels: {
      codeBlock: { wrap: 'Zawijaj wiersze', unwrap: 'Nie zawijaj wierszy' },
    },
  });
  toggle(root, 1);
  expect(wrapLabels(root)).toEqual(['Zawijaj wiersze', 'Nie zawijaj wierszy']);

  await update(root, {
    markdown,
    accessibilityLabels: { codeBlock: { wrap: 'Zawijaj wiersze' } },
  });
  expect(wrapLabels(root)).toEqual(['Zawijaj wiersze', 'Disable line wrap']);

  await update(root, { markdown });
  expect(wrapLabels(root)).toEqual(['Wrap lines', 'Disable line wrap']);
  expect(wrapped(root)).toEqual([false, true]);
});
