/**
 * The native side receives a complete object — Android's `ReadableMap.getBoolean`
 * throws on a missing or non-boolean field — so every public shorthand has to
 * normalize to seven real booleans here.
 */
import { normalizeMarkdownShortcuts } from '../src/normalizeMarkdownShortcuts';

const ALL_OFF = {
  heading: false,
  unorderedList: false,
  orderedList: false,
  blockquote: false,
  admonition: false,
  codeBlock: false,
  taskList: false,
};
const ALL_ON = {
  heading: true,
  unorderedList: true,
  orderedList: true,
  blockquote: true,
  admonition: true,
  codeBlock: true,
  taskList: true,
};

describe('normalizeMarkdownShortcuts', () => {
  it('defaults to off when the prop is omitted', () => {
    expect(normalizeMarkdownShortcuts(undefined)).toEqual(ALL_OFF);
  });

  it('treats the boolean shorthand as all-or-nothing', () => {
    expect(normalizeMarkdownShortcuts(true)).toEqual(ALL_ON);
    expect(normalizeMarkdownShortcuts(false)).toEqual(ALL_OFF);
  });

  it('enables only the families named in a config object', () => {
    expect(normalizeMarkdownShortcuts({ heading: true })).toEqual({
      ...ALL_OFF,
      heading: true,
    });
    expect(
      normalizeMarkdownShortcuts({ unorderedList: true, orderedList: true })
    ).toEqual({ ...ALL_OFF, unorderedList: true, orderedList: true });
    expect(normalizeMarkdownShortcuts({ blockquote: true })).toEqual({
      ...ALL_OFF,
      blockquote: true,
    });
    expect(normalizeMarkdownShortcuts({ admonition: true })).toEqual({
      ...ALL_OFF,
      admonition: true,
    });
    expect(normalizeMarkdownShortcuts({ codeBlock: true })).toEqual({
      ...ALL_OFF,
      codeBlock: true,
    });
    expect(normalizeMarkdownShortcuts({ taskList: true })).toEqual({
      ...ALL_OFF,
      taskList: true,
    });
  });

  it('honors an explicit false alongside an enabled family', () => {
    expect(
      normalizeMarkdownShortcuts({ heading: true, orderedList: false })
    ).toEqual({ ...ALL_OFF, heading: true });
  });

  it('falls back to off for values the type system cannot stop', () => {
    expect(normalizeMarkdownShortcuts(null)).toEqual(ALL_OFF);
    expect(normalizeMarkdownShortcuts('yes')).toEqual(ALL_OFF);
    expect(normalizeMarkdownShortcuts({ heading: 'yes' })).toEqual(ALL_OFF);
    expect(normalizeMarkdownShortcuts({ heading: undefined })).toEqual(ALL_OFF);
  });
});
