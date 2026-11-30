import { normalizeMarkdownStyle } from '../src/normalizeMarkdownStyle';
import { normalizeMarkdownStyle as normalizeWebStyle } from '../src/normalizeMarkdownStyle.web';
import { buildStyles } from '../src/web/styles';

const TEXT_BLOCKS = [
  'paragraph',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'blockquote',
  'list',
] as const;

describe('letterSpacing and lineHeightMode', () => {
  it('default to no letter spacing and a minimum line height', () => {
    const style = normalizeMarkdownStyle({});
    for (const block of TEXT_BLOCKS) {
      expect(style[block]).toMatchObject({
        letterSpacing: 0,
        lineHeightMode: 'minimum',
      });
    }
  });

  it('pass through per block', () => {
    const style = normalizeMarkdownStyle({
      h1: {
        fontSize: 40,
        lineHeight: 40,
        letterSpacing: -0.8,
        lineHeightMode: 'exact',
      },
      paragraph: { letterSpacing: 0.5 },
      list: { lineHeightMode: 'exact' },
    });
    expect(style.h1).toMatchObject({
      lineHeight: 40,
      letterSpacing: -0.8,
      lineHeightMode: 'exact',
    });
    expect(style.paragraph).toMatchObject({
      letterSpacing: 0.5,
      lineHeightMode: 'minimum',
    });
    expect(style.list).toMatchObject({
      letterSpacing: 0,
      lineHeightMode: 'exact',
    });
    expect(style.h2).toMatchObject({
      letterSpacing: 0,
      lineHeightMode: 'minimum',
    });
  });

  // A design token without a letterSpacing spreads `letterSpacing: undefined` over the default.
  it('resolve undefined and invalid values to the defaults', () => {
    const style = normalizeMarkdownStyle({
      paragraph: { letterSpacing: undefined, lineHeightMode: undefined },
      // @ts-expect-error -- an untyped caller passing a mode that does not exist
      h1: { letterSpacing: Number.NaN, lineHeightMode: 'fixed' },
    });
    expect(style.paragraph).toMatchObject({
      letterSpacing: 0,
      lineHeightMode: 'minimum',
    });
    expect(style.h1).toMatchObject({
      letterSpacing: 0,
      lineHeightMode: 'minimum',
    });
  });

  it('set letter-spacing on web blocks that have one', () => {
    const styles = buildStyles(
      normalizeWebStyle({
        h1: { letterSpacing: -0.8 },
        blockquote: { letterSpacing: 1 },
        list: { letterSpacing: 0.25 },
      })
    );
    expect(styles.h1.letterSpacing).toBe(-0.8);
    expect(styles.blockquote.letterSpacing).toBe(1);
    expect(styles.list.letterSpacing).toBe(0.25);
    // Unset, so a paragraph inside a quote takes the quote's letter spacing.
    expect(styles.paragraph.letterSpacing).toBeUndefined();
  });
});
