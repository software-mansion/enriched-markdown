/**
 * @jest-environment jsdom
 */
import { act, StrictMode, type ComponentProps } from 'react';
import { createRoot, type Root } from 'react-dom/client';
import { TextEncoder } from 'util';
import { loadParser } from '../parseMarkdown';

globalThis.TextEncoder ??= TextEncoder as typeof globalThis.TextEncoder;
const { EnrichedMarkdownText } =
  require('../EnrichedMarkdownText') as typeof import('../EnrichedMarkdownText');

(
  globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }
).IS_REACT_ACT_ENVIRONMENT = true;

type Props = ComponentProps<typeof EnrichedMarkdownText>;
type Animation = NonNullable<Props['streamingConfig']>['animation'];

const originalMatchMedia = window.matchMedia;
let container: HTMLDivElement;
let root: Root;
let animate: jest.Mock;

beforeAll(() => loadParser());

beforeEach(() => {
  jest.useFakeTimers();
  animate = jest.fn();
  Element.prototype.animate = animate;
  container = document.createElement('div');
  document.body.appendChild(container);
  root = createRoot(container);
});

afterEach(() => {
  act(() => root.unmount());
  container.remove();
  window.matchMedia = originalMatchMedia;
  jest.useRealTimers();
});

function show(markdown: string, animation?: Animation, props?: Props): void {
  act(() =>
    root.render(
      <EnrichedMarkdownText
        markdown={markdown}
        streaming
        streamingConfig={{ animation }}
        {...props}
      />
    )
  );
}

function wait(milliseconds: number): void {
  act(() => jest.advanceTimersByTime(milliseconds));
}

function opacityOf(text: string): number {
  const walker = document.createTreeWalker(container, NodeFilter.SHOW_TEXT);
  while (walker.nextNode()) {
    const node = walker.currentNode;
    if (!node.textContent?.includes(text)) continue;
    let opacity = 1;
    for (
      let element = node.parentElement;
      element && element !== container;
      element = element.parentElement
    ) {
      opacity *= Number(element.style.opacity || 1);
    }
    return opacity;
  }
  throw new Error(`No text '${text}'`);
}

function animatedTags(): string[] {
  return animate.mock.contexts.map((element) => (element as Element).tagName);
}

describe('fade', () => {
  it('fades in what arrived and leaves the text before it', () => {
    show('Hello');
    expect(opacityOf('Hello')).toBe(0);
    wait(300);
    expect(opacityOf('Hello')).toBe(1);

    show('Hello brave world');
    expect(opacityOf('Hello')).toBe(1);
    expect(opacityOf('brave world')).toBe(0);
    wait(100);
    expect(opacityOf('brave world')).toBeGreaterThan(0.5);
    expect(opacityOf('brave world')).toBeLessThan(1);
    wait(300);
    expect(opacityOf('brave world')).toBe(1);
    expect(container.textContent).toBe('Hello brave world');
  });

  it('keeps the elements of words still fading in', () => {
    show('One ');
    const word = container.querySelector('p span');
    wait(50);
    show('One two');
    expect(container.querySelector('p span')).toBe(word);
    expect(opacityOf('One')).toBeGreaterThan(opacityOf('two'));
  });

  it.each([
    ['an image', '![a](https://example.com/a.png)', 'img'],
    ['a thematic break', '***\n', 'hr'],
    ['display math in a list', '- $$x$$ is', 'li [role=math]'],
  ])('fades in %s', (_, markdown, selector) => {
    show('One');
    wait(300);
    show(`One\n\n${markdown}`);
    const element = container.querySelector<HTMLElement>(selector)!;
    expect(element.style.opacity).toBe('0');
    wait(300);
    expect(element.style.opacity).toBe('');
  });

  it('fades in what the end of the stream lets through', () => {
    show('Hello');
    wait(300);
    show('Hello world', 'fade', { streaming: false });
    expect(opacityOf('world')).toBe(0);
    wait(300);
    expect(opacityOf('world')).toBe(1);
  });

  it('goes on after another render of the same text', () => {
    show('Hello', 'fade');
    wait(50);
    show('Hello', 'fade', { markdownStyle: { paragraph: { fontSize: 20 } } });
    expect(opacityOf('Hello')).toBeGreaterThan(0);
    expect(opacityOf('Hello')).toBeLessThan(1);
    wait(300);
    expect(opacityOf('Hello')).toBe(1);
  });

  it('works under StrictMode', () => {
    const showStrict = (markdown: string) =>
      act(() =>
        root.render(
          <StrictMode>
            <EnrichedMarkdownText markdown={markdown} streaming />
          </StrictMode>
        )
      );
    showStrict('Hello');
    expect(opacityOf('Hello')).toBe(0);
    wait(300);
    showStrict('Hello world');
    expect(opacityOf('Hello')).toBe(1);
    expect(opacityOf('world')).toBe(0);
    wait(300);
    expect(opacityOf('world')).toBe(1);
  });

  it('fades a list marker and inline code with their first character', () => {
    show('- one `two`');
    const marker = container.querySelector<HTMLElement>('li > span')!;
    const code = container.querySelector<HTMLElement>('code')!;
    wait(100);
    expect(Number(marker.style.opacity)).toBeCloseTo(opacityOf('one'));
    expect(Number(code.style.opacity)).toBeCloseTo(opacityOf('one'));
    expect(opacityOf('two')).toBeCloseTo(opacityOf('one'));
    wait(300);
    expect(marker.style.opacity).toBe('');
    expect(code.style.opacity).toBe('');
  });

  it('keeps a task checkbox shown when its text arrives', () => {
    show('- [ ] One\n- [ ] ');
    const checkbox = container.querySelectorAll('input')[1]!;
    expect(checkbox.style.opacity).toBe('0');
    wait(300);
    show('- [ ] One\n- [ ] Two');
    expect(container.querySelectorAll('input')[1]).toBe(checkbox);
    expect(checkbox.style.opacity).toBe('');
    expect(opacityOf('Two')).toBe(0);
  });
});

describe('gradient', () => {
  it('follows the end of the text and settles when the stream ends', () => {
    show('0123456789', { type: 'gradient', length: 5 });
    wait(1000);
    expect(opacityOf('4')).toBe(1);
    expect(opacityOf('7')).toBeCloseTo(0.4);
    expect(opacityOf('9')).toBe(0);

    show('0123456789', { type: 'gradient', length: 5 }, { streaming: false });
    wait(100);
    expect(opacityOf('9')).toBeLessThan(1);
    wait(200);
    expect(container.querySelector('p')?.innerHTML).toBe('0123456789');
  });

  it.each<[string, Animation, Props]>([
    ['the stream starts again', 'gradient', { streaming: false }],
    ['the animation changes', 'fade', {}],
  ])('leaves the text shown before %s', (_, animation, props) => {
    show('0123456789', animation, props);
    wait(1000);
    show('0123456789 new', 'gradient');
    expect(opacityOf('0123456789')).toBe(1);
    wait(1000);
    expect(opacityOf('0123456789')).toBe(1);
    expect(opacityOf('w')).toBe(0);
  });

  it('mixes its colors into the text', () => {
    const setColor = jest.spyOn(CSSStyleDeclaration.prototype, 'color', 'set');
    show('01234', {
      type: 'gradient',
      length: 5,
      startColor: 'var(--start)',
      endColor: 'red',
    });
    setColor.mockClear();
    wait(1000);
    expect(setColor.mock.lastCall?.[0]).toBe(
      'color-mix(in srgb, color-mix(in srgb, var(--start) 0%, red) 100%, currentColor)'
    );
    setColor.mockRestore();
  });

  it.each([
    ['a block follows', 'Hello\n\n```\ncode'],
    ['the next block is held back', 'Hello\n\n| a | b |'],
  ])('settles when %s', (_, markdown) => {
    show('Hello', 'gradient');
    wait(1000);
    expect(opacityOf('o')).toBe(0);
    show(markdown, 'gradient');
    wait(300);
    expect(container.querySelector('p')?.textContent).toBe('Hello');
    expect(opacityOf('o')).toBe(1);
  });

  it('keeps a character of several code units whole', () => {
    show('Hi 👩‍👩‍👧', 'gradient');
    expect(
      [...container.querySelectorAll('p span')].map((span) => span.textContent)
    ).toEqual(['H', 'i', ' ', '👩‍👩‍👧']);
  });
});

describe('blocks', () => {
  const table = 'Intro\n\n| a | b |\n| --- | --- |\n| 1 | 2 |\n';

  it('fade in once, then row by row', () => {
    show('Intro');
    expect(animate).not.toHaveBeenCalled();
    show(table);
    expect(animatedTags()).toEqual(['DIV']);
    show(`${table}| 3 | 4 |\n`);
    expect(animatedTags()).toEqual(['DIV', 'TR']);
  });

  it('fade in as a whole, without their text', () => {
    show('> Hello\n\n```\ncode\n```\n');
    expect(animatedTags()).toEqual(['BLOCKQUOTE', 'DIV']);
    expect(opacityOf('Hello')).toBe(1);
  });
});

describe('without an animation', () => {
  it('shows the text once the animation is turned off', () => {
    show('Hello', 'gradient');
    wait(1000);
    show('Hello', 'none');
    expect(container.querySelector('p')?.innerHTML).toBe('Hello');
  });

  it('shows new content at once under reduced motion', () => {
    window.matchMedia = (() => ({
      matches: true,
      addEventListener: () => {},
      removeEventListener: () => {},
    })) as unknown as typeof window.matchMedia;
    show('Hello');
    show('Hello world\n\n> Quote');
    expect(animate).not.toHaveBeenCalled();
    expect(container.querySelector('p')?.innerHTML).toBe('Hello world');
  });
});
