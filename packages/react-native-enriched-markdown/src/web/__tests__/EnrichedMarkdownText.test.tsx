/**
 * @jest-environment jsdom
 */
// Every commit must already show the markdown it was given (#1082): a
// virtualized list measures rows in layout effects, and a recycled row must
// not show the previous item. Driven through react-dom with the real WASM.
import { act, useLayoutEffect, useRef } from 'react';
import { createRoot, type Root } from 'react-dom/client';
import { TextEncoder } from 'util';
import type { EnrichedMarkdownTextProps } from '../../types/MarkdownTextProps.web';
import {
  isParserReady,
  loadParser,
  subscribeParserReady,
} from '../parseMarkdown';

// jsdom has no TextEncoder, which the block collector reads at module load.
globalThis.TextEncoder ??= TextEncoder as typeof globalThis.TextEncoder;
// Not the package entry: it also loads the input, which preloads the parser.
const { EnrichedMarkdownText } =
  require('../EnrichedMarkdownText') as typeof import('../EnrichedMarkdownText');

(
  globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }
).IS_REACT_ACT_ENVIRONMENT = true;

// What the DOM held when each commit's layout effects ran.
function Probe({
  markdown,
  latexMath,
  commits,
}: {
  markdown: string;
  latexMath?: boolean;
  commits: string[];
}) {
  const ref = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    commits.push(ref.current?.textContent ?? '');
  });
  return (
    <div ref={ref}>
      <EnrichedMarkdownText markdown={markdown} md4cFlags={{ latexMath }} />
    </div>
  );
}

let container: HTMLDivElement;
let root: Root;

beforeEach(() => {
  container = document.createElement('div');
  document.body.appendChild(container);
  root = createRoot(container);
});

afterEach(() => {
  act(() => root.unmount());
  container.remove();
});

// Runs first: the parser is module state, loaded once for the whole file.
it('renders nothing until the first WASM load, then the markdown', async () => {
  expect(isParserReady()).toBe(false);
  const commits: string[] = [];

  act(() => root.render(<Probe markdown="Hello" commits={commits} />));
  expect(commits).toEqual(['']);

  // The component starts the load itself, so only wait for it to land. Only
  // the markdown re-renders then, not the probe.
  await act(
    () =>
      new Promise<void>((resolve) => {
        const unsubscribe = subscribeParserReady(() => {
          unsubscribe();
          resolve();
        });
      })
  );
  expect(container.textContent).toBe('Hello');
});

describe('once the WASM has loaded', () => {
  beforeAll(() => loadParser());

  it.each([true, false])(
    'shows the markdown in the first commit (latexMath: %s)',
    (latexMath) => {
      const commits: string[] = [];

      act(() =>
        root.render(
          <Probe markdown="Hello" latexMath={latexMath} commits={commits} />
        )
      );

      expect(commits).toEqual(['Hello']);
    }
  );

  it('shows the new markdown in the commit that changes it', () => {
    const commits: string[] = [];

    act(() => root.render(<Probe markdown="Row A" commits={commits} />));
    act(() => root.render(<Probe markdown="Row B" commits={commits} />));
    act(() => root.render(<Probe markdown="Row A" commits={commits} />));

    expect(commits).toEqual(['Row A', 'Row B', 'Row A']);
  });

  it('clamps the whole document inside the styled container', () => {
    const containerStyle = {
      display: 'flex',
      overflow: 'visible',
      padding: 8,
    } as const;

    let initialClamp: HTMLDivElement | undefined;
    let initialBlock: HTMLDivElement | undefined;
    let initialParagraphs: Element[] | undefined;

    function check(props: EnrichedMarkdownTextProps, expectedLines?: number) {
      act(() =>
        root.render(
          <EnrichedMarkdownText
            markdown={'First\n\nSecond\n\nThird'}
            containerStyle={containerStyle}
            selectable={false}
            {...props}
          />
        )
      );
      const wrapper = container.firstElementChild as HTMLDivElement;
      expect(wrapper.textContent).toBe('FirstSecondThird');
      expect(wrapper.hasAttribute('numberOfLines')).toBe(false);
      expect(wrapper.hasAttribute('ellipsizeMode')).toBe(false);
      // jsdom exposes the prefixed properties under React's spelling.
      const style = wrapper.style as CSSStyleDeclaration & {
        WebkitBoxOrient?: string;
        WebkitLineClamp?: number | string;
      };
      expect(style.padding).toBe('8px');
      expect(style.overflowWrap).toBe('break-word');
      expect(style.userSelect).toBe('none');
      expect(style.display).toBe('flex');
      expect(style.flexDirection).toBe('column');
      expect(style.overflow).toBe('visible');
      expect(style.WebkitBoxOrient).toBeFalsy();
      expect(style.WebkitLineClamp).toBeFalsy();

      expect(wrapper.childElementCount).toBe(1);
      const clamp = wrapper.firstElementChild as HTMLDivElement;
      expect(clamp.tagName).toBe('DIV');
      const clampStyle = clamp.style as typeof style;
      expect(clampStyle.padding).toBe('');

      expect(clamp.childElementCount).toBe(1);
      const block = clamp.firstElementChild as HTMLDivElement;
      expect(block.tagName).toBe('DIV');
      const paragraphs = [...block.querySelectorAll(':scope > p')];
      expect(paragraphs).toHaveLength(3);

      initialClamp ??= clamp;
      initialBlock ??= block;
      initialParagraphs ??= paragraphs;
      expect(clamp).toBe(initialClamp);
      expect(block).toBe(initialBlock);
      expect(paragraphs).toEqual(initialParagraphs);

      if (expectedLines === undefined) {
        expect(clampStyle.display).toBe('contents');
        expect(clampStyle.WebkitBoxOrient).toBeFalsy();
        expect(clampStyle.WebkitLineClamp).toBeFalsy();
        expect(clampStyle.overflow).toBe('');
        expect(block.style.display).toBe('contents');
        return;
      }

      expect(clampStyle.display).toBe('-webkit-box');
      expect(clampStyle.WebkitBoxOrient).toBe('vertical');
      expect(String(clampStyle.WebkitLineClamp)).toBe(String(expectedLines));
      expect(clampStyle.overflow).toBe('hidden');
      expect(block.style.display).toBe('block');
    }

    check({});
    check({ numberOfLines: 2 }, 2);
    check({ numberOfLines: 1, ellipsizeMode: 'tail' }, 1);
    check({ numberOfLines: 0 });
    check({ numberOfLines: 1, ellipsizeMode: 'head' }, 1);
    check({ numberOfLines: 1, ellipsizeMode: 'middle' }, 1);
    check({ numberOfLines: 2, ellipsizeMode: 'clip' }, 2);
    check({ numberOfLines: 1.5 });
    check({ numberOfLines: -1 });
  });

  it('preserves checkbox and spoiler state when toggling numberOfLines', () => {
    const markdown = '- [ ] first\n- [ ] second\n\n||alpha|| and ||beta||';

    function renderWithLines(numberOfLines: number) {
      act(() =>
        root.render(
          <EnrichedMarkdownText
            markdown={markdown}
            numberOfLines={numberOfLines}
          />
        )
      );
    }

    function isSpoilerRevealed(spoiler: HTMLElement): boolean {
      return (
        spoiler.hasAttribute('data-revealed') &&
        (spoiler.firstElementChild as HTMLElement).style.opacity === ''
      );
    }

    renderWithLines(0);
    const [firstCheckbox, secondCheckbox] = [
      ...container.querySelectorAll<HTMLInputElement>('input[type="checkbox"]'),
    ];
    const [firstSpoiler, secondSpoiler] = [
      ...container.querySelectorAll<HTMLElement>('.enrm-spoiler'),
    ];
    expect(firstCheckbox).toBeDefined();
    expect(secondCheckbox).toBeDefined();
    expect(firstSpoiler).toBeDefined();
    expect(secondSpoiler).toBeDefined();

    expect(firstCheckbox!.checked).toBe(false);
    expect(secondCheckbox!.checked).toBe(false);
    expect(isSpoilerRevealed(firstSpoiler!)).toBe(false);
    expect(isSpoilerRevealed(secondSpoiler!)).toBe(false);

    act(() => {
      firstCheckbox!.click();
      firstSpoiler!.click();
    });
    expect(firstCheckbox!.checked).toBe(true);
    expect(isSpoilerRevealed(firstSpoiler!)).toBe(true);
    expect(secondCheckbox!.checked).toBe(false);
    expect(isSpoilerRevealed(secondSpoiler!)).toBe(false);

    // 0 -> positive must not remount the document subtree.
    renderWithLines(2);
    expect([...container.querySelectorAll('input[type="checkbox"]')]).toEqual([
      firstCheckbox,
      secondCheckbox,
    ]);
    expect([...container.querySelectorAll('.enrm-spoiler')]).toEqual([
      firstSpoiler,
      secondSpoiler,
    ]);
    expect(firstCheckbox!.checked).toBe(true);
    expect(isSpoilerRevealed(firstSpoiler!)).toBe(true);
    expect(secondCheckbox!.checked).toBe(false);
    expect(isSpoilerRevealed(secondSpoiler!)).toBe(false);

    act(() => {
      secondCheckbox!.click();
      secondSpoiler!.click();
    });
    expect(secondCheckbox!.checked).toBe(true);
    expect(isSpoilerRevealed(secondSpoiler!)).toBe(true);

    // positive -> 0 must also keep state from before and during clamping.
    renderWithLines(0);
    expect([...container.querySelectorAll('input[type="checkbox"]')]).toEqual([
      firstCheckbox,
      secondCheckbox,
    ]);
    expect([...container.querySelectorAll('.enrm-spoiler')]).toEqual([
      firstSpoiler,
      secondSpoiler,
    ]);
    expect(firstCheckbox!.checked).toBe(true);
    expect(secondCheckbox!.checked).toBe(true);
    expect(isSpoilerRevealed(firstSpoiler!)).toBe(true);
    expect(isSpoilerRevealed(secondSpoiler!)).toBe(true);
  });

  it('draws admonitionTitles, skipping an empty one', () => {
    act(() =>
      root.render(
        <EnrichedMarkdownText
          markdown={'> [!WARNING]\n> a\n\n> [!TIP]\n> b\n\n> [!NOTE]\n> c'}
          admonitionTitles={{ warning: 'Uwaga', tip: '' }}
        />
      )
    );
    const titles = [...container.querySelectorAll('bdi')].map(
      (el) => el.textContent
    );
    expect(titles).toEqual(['Uwaga', 'Note']);
    // A long title must not squeeze the icon.
    expect(container.querySelector('svg')!.style.flexShrink).toBe('0');
  });

  // Last: registering KaTeX is module state that later tests would see.
  it('re-renders mounted math when KaTeX is registered after mount', () => {
    const { registerKaTeX } = require('../katex') as typeof import('../katex');

    act(() =>
      root.render(
        <EnrichedMarkdownText
          markdown="Area: $x^2$"
          md4cFlags={{ latexMath: true }}
        />
      )
    );
    // katex is not installed here, so the source shows as text.
    expect(container.querySelector('.fake-katex')).toBeNull();
    expect(container.textContent).toContain('x^2');

    act(() =>
      registerKaTeX({
        renderToString: (expression) =>
          `<span class="fake-katex">${expression}</span>`,
      })
    );

    expect(container.querySelector('.fake-katex')?.textContent).toBe('x^2');
  });
});
