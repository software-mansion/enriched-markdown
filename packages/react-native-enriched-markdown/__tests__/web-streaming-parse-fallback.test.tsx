/**
 * @jest-environment jsdom
 */
import { TextEncoder } from 'node:util';
import { act } from 'react';
import { createRoot } from 'react-dom/client';
import { loadParser } from '../src/web/parseMarkdown';

Object.assign(globalThis, { TextEncoder, IS_REACT_ACT_ENVIRONMENT: true });
const { EnrichedMarkdownText } = jest.requireActual<
  typeof import('../src/web/EnrichedMarkdownText')
>('../src/web/EnrichedMarkdownText');

jest.mock('../src/web/parseMarkdown', () => ({
  ...jest.requireActual('../src/web/parseMarkdown'),
  parseStreamingMarkdownSync: () => {
    throw new Error('streaming parse failed');
  },
}));

beforeAll(() => loadParser());

it('renders with the plain parser when the streaming parse throws', async () => {
  const warn = jest.spyOn(console, 'warn').mockImplementation(() => {});
  const container = document.createElement('div');
  const root = createRoot(container);
  await act(async () => {
    root.render(<EnrichedMarkdownText markdown="**hello**" streaming />);
  });
  await act(async () => {
    root.render(<EnrichedMarkdownText markdown="**hello** world" streaming />);
  });
  expect(container.querySelector('pre')).toBeNull();
  expect(container.querySelector('strong')?.textContent).toBe('hello');
  expect(
    warn.mock.calls.filter(([message]) =>
      String(message).includes('Streaming parse failed')
    )
  ).toHaveLength(1);
  warn.mockRestore();
  act(() => root.unmount());
});
