// Type declarations for the emscripten-generated highlighter module.
// highlighter.js is produced by cpp/wasm/build-highlight.mjs and committed to git.

export interface HighlighterModule {
  _free(pointer: number): void;
  // cpp/wasm/highlight_wasm.cpp; every string argument is a UTF-8 pointer.
  _registerGrammar(id: number, path: number): number;
  // Token count, then (start, end, type) triplets.
  _highlight(code: number, language: number): number;
  // Longest code _highlight colors, in UTF-8 bytes.
  _maxHighlightBytes(): number;
  // Re-created when the heap grows: read it after every call into the module.
  HEAPU32: Uint32Array;
  FS: {
    mkdirTree(path: string): void;
    writeFile(path: string, data: Uint8Array): void;
    unlink(path: string): void;
  };
  loadDynamicLibrary(
    path: string,
    flags: { loadAsync: true; global: boolean; nodelete: boolean }
  ): Promise<void>;
  stringToNewUTF8(text: string): number;
}

declare function createHighlighterModule(): Promise<HighlighterModule>;
export default createHighlighterModule;
