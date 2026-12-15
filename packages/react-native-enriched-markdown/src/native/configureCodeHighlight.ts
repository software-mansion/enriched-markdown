import type { CodeHighlightConfig } from '../web/codeHighlight';

/**
 * Web-only: native reads these keys from the app's `package.json` at build
 * time, so this does nothing here. Exported so code shared with web can call
 * it unconditionally.
 */
export function configureCodeHighlight(_config: CodeHighlightConfig): void {}
