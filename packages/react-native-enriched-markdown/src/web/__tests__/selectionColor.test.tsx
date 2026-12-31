/**
 * @jest-environment jsdom
 */
import { act } from 'react';
import { createRoot, type TestInstance } from 'test-renderer';
import { TextEncoder } from 'util';
import type { EnrichedMarkdownTextProps } from '../../types/MarkdownTextProps.web';
import { ENRM_SELECTION_BG_VAR, ENRM_TEXT_CLASS } from '../globalStyles';
import { loadParser } from '../parseMarkdown';

jest.mock('react-native', () => ({
  Platform: { OS: 'web' },
  processColor: (color: unknown) => color,
}));

// This markdown fails to parse, so the text renders its fallback wrapper.
jest.mock('../parseMarkdown', () => {
  const actual = jest.requireActual('../parseMarkdown');
  return {
    ...actual,
    parseMarkdownSync: (markdown: string, ...rest: unknown[]) => {
      if (markdown === 'unparseable') throw new Error('Parse failed');
      return actual.parseMarkdownSync(markdown, ...rest);
    },
  };
});

globalThis.TextEncoder ??= TextEncoder as typeof globalThis.TextEncoder;
const { EnrichedMarkdownText } =
  require('../EnrichedMarkdownText') as typeof import('../EnrichedMarkdownText');

beforeAll(() => loadParser());
beforeEach(() => jest.spyOn(console, 'error').mockImplementation(() => {}));
afterEach(() => jest.restoreAllMocks());

async function wrapper(
  props: EnrichedMarkdownTextProps,
  content: string
): Promise<TestInstance> {
  const root = createRoot();
  await act(async () => {
    await root.render(<EnrichedMarkdownText {...props} />);
  });
  const [element] = root.container.queryAll(
    (instance) =>
      instance.type === 'div' && instance.props.className === ENRM_TEXT_CLASS
  );
  if (!element) throw new Error('EnrichedMarkdownText rendered no wrapper');
  expect(
    element.queryAll((instance) => instance.type === content)
  ).toHaveLength(1);
  return element;
}

it('applies the selection rule only to a text given a selectionColor', async () => {
  await wrapper({ markdown: 'Text' }, 'p');
  const css = document.getElementById('enrm-selection-style')!.textContent;
  expect(css).toBe(
    `.${ENRM_TEXT_CLASS}[data-selection-color] ::selection { background-color: var(${ENRM_SELECTION_BG_VAR}); }`
  );
});

describe.each([
  ['a parsed text', 'Text', 'p'],
  ['the parse-error fallback', 'unparseable', 'pre'],
])('%s', (_, markdown, content) => {
  it.each([undefined, ''])(
    'leaves the browser its own highlight with selectionColor %p',
    async (selectionColor) => {
      const element = await wrapper({ markdown, selectionColor }, content);
      expect(element.props['data-selection-color']).toBeUndefined();
      expect(element.props.style[ENRM_SELECTION_BG_VAR]).toBeUndefined();
    }
  );

  it('draws the selection in the selectionColor given', async () => {
    const element = await wrapper(
      { markdown, selectionColor: '#ffd54f' },
      content
    );
    expect(element.props['data-selection-color']).toBe('');
    expect(element.props.style[ENRM_SELECTION_BG_VAR]).toBe('#ffd54f');
  });
});
