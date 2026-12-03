import type { KaTeXInstance } from '../web/katex';

/**
 * Web-only: native renders math with RaTeX, so this does nothing here. Exported
 * so code shared with web can call it unconditionally.
 */
export function registerKaTeX(_katex: KaTeXInstance): void {}
