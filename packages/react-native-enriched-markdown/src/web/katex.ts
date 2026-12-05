export interface KaTeXInstance {
  renderToString(
    expression: string,
    options?: {
      displayMode?: boolean;
      throwOnError?: boolean;
      trust?: boolean | ((context: { command: string }) => boolean);
      output?: 'html' | 'mathml' | 'htmlAndMathml';
    }
  ): string;
}

// `undefined` until the first lookup; `null` when KaTeX is not installed.
let katexInstance: KaTeXInstance | null | undefined;
const katexListeners = new Set<() => void>();

/** Notifies `listener` when `registerKaTeX` changes the instance. */
export function subscribeKaTeX(listener: () => void): () => void {
  katexListeners.add(listener);
  return () => {
    katexListeners.delete(listener);
  };
}

/**
 * Hands the library a KaTeX instance for web math rendering.
 *
 * Call it with every web bundler except Metro: the automatic
 * `require('katex')` lookup resolves in some bundlers and modes (Vite's dev
 * server) but not others (webpack 5, Vite 7 production builds). Call it once,
 * ideally at app startup: `registerKaTeX(katex)`. Components already on screen
 * re-render with it.
 */
export function registerKaTeX(katex: KaTeXInstance): void {
  if (katexInstance === katex) return;
  katexInstance = katex;
  katexListeners.forEach((listener) => listener());
}

/** Lazily loads KaTeX. Returns null if not installed. */
export function loadKaTeX(): KaTeXInstance | null {
  if (katexInstance === undefined) {
    katexInstance = null;
    try {
      // `require` does not exist in strict ESM, so this throws there and
      // `registerKaTeX` is the way in.
      const mod = require('katex');
      const candidate = (mod?.default ?? mod) as KaTeXInstance | null;
      if (typeof candidate?.renderToString === 'function') {
        katexInstance = candidate;
      }
    } catch {
      // katex not installed — math rendering will be skipped
    }
  }
  return katexInstance;
}
