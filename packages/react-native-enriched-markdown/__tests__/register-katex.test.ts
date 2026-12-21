import type { KaTeXInstance } from '../src/web/katex';

function freshKaTeXModule(): typeof import('../src/web/katex') {
  let mod!: typeof import('../src/web/katex');
  jest.isolateModules(() => {
    mod = require('../src/web/katex');
  });
  return mod;
}

const fakeKaTeX: KaTeXInstance = { renderToString: () => '<math></math>' };

it('uses the registered instance', () => {
  const { registerKaTeX, loadKaTeX } = freshKaTeXModule();
  registerKaTeX(fakeKaTeX);
  expect(loadKaTeX()).toBe(fakeKaTeX);
});

it('lets a registration replace an earlier failed lookup', () => {
  // Stand-in for a bundler where `require('katex')` fails (strict ESM, or not
  // installed); `virtual` because katex is not a dependency of this package.
  jest.doMock(
    'katex',
    () => {
      throw new Error('not installed');
    },
    { virtual: true }
  );
  try {
    const { registerKaTeX, loadKaTeX } = freshKaTeXModule();
    expect(loadKaTeX()).toBeNull();
    registerKaTeX(fakeKaTeX);
    expect(loadKaTeX()).toBe(fakeKaTeX);
  } finally {
    jest.dontMock('katex');
  }
});

it('is a no-op on native, so shared code can call it unconditionally', () => {
  const { registerKaTeX } = require('../src/native/registerKaTeX');
  expect(() => registerKaTeX(fakeKaTeX)).not.toThrow();
});
