import { useEffect, useMemo, useSyncExternalStore } from 'react';
import { GRAMMAR_FOR_LANGUAGE, GRAMMAR_LOADERS } from './codeHighlightGrammars';
import type { HighlighterModule } from 'react-native-enriched-markdown/web-highlight/highlighter.js';
import type { ASTNode } from './types';

/** `(start, end, type)` triplets in UTF-16 units, `type` indexing {@link SYNTAX_TOKEN_KEYS}. */
export type HighlightTokens = Uint32Array;

/** `Markdown::HighlightTokenType` order, as `codeBlock.syntaxColors` keys. */
export const SYNTAX_TOKEN_KEYS = [
  'keyword',
  'operatorColor',
  'punctuation',
  'string',
  'number',
  'constant',
  'comment',
  'function',
  'type',
  'variable',
  'property',
  'tag',
  'attribute',
  'embedded',
] as const;

// A chunk that fails to download is fetched again after each of these delays,
// then when a block that needs it mounts or its code changes. Safari remembers
// a failed import of an ES module, so a chunk from Vite, Rollup or esbuild
// stays failed there until the page reloads.
const RETRY_DELAYS_MS = [500, 2000, 8000];

let modulePromise: Promise<HighlighterModule> | null = null;
let loadedModule: HighlighterModule | null = null;
const grammarLoads = new Map<string, Promise<void>>();
const readyGrammars = new Set<string>();
const listeners = new Set<() => void>();

export function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

function withStrings<T>(
  module: HighlighterModule,
  strings: string[],
  body: (pointers: number[]) => T
): T {
  const pointers = strings.map((text) => module.stringToNewUTF8(text));
  try {
    return body(pointers);
  } finally {
    pointers.forEach((pointer) => module._free(pointer));
  }
}

const grammarIdFor = (language: string) =>
  GRAMMAR_FOR_LANGUAGE.get(language.toLowerCase());

async function download<T>(load: () => Promise<T>): Promise<T> {
  for (const delay of RETRY_DELAYS_MS) {
    try {
      return await load();
    } catch {
      await new Promise((resolve) => setTimeout(resolve, delay));
    }
  }
  return load();
}

// A chunk that downloaded but does not load (a CSP without
// 'wasm-unsafe-eval', say) stays failed.
function install<T, R>(
  load: () => Promise<T>,
  setUp: (chunk: T) => Promise<R>,
  forget: () => void
): Promise<R> {
  return download(load).then(setUp, (error) => {
    forget();
    throw error;
  });
}

function loadModule(): Promise<HighlighterModule> {
  modulePromise ??= install(
    () => import('react-native-enriched-markdown/web-highlight/highlighter.js'),
    async (factory) => {
      const module = await factory.default();
      module.FS.mkdirTree('/grammars');
      loadedModule = module;
      return module;
    },
    () => {
      modulePromise = null;
    }
  );
  return modulePromise;
}

function decodeBase64(base64: string): Uint8Array {
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

async function registerGrammar(
  module: HighlighterModule,
  id: string,
  base64: string
) {
  const path = `/grammars/${id}.so`;
  module.FS.writeFile(path, decodeBase64(base64));
  let registered: number;
  try {
    await module.loadDynamicLibrary(path, {
      loadAsync: true,
      global: false,
      nodelete: true,
    });
    registered = withStrings(module, [id, path], ([idPtr, pathPtr]) =>
      module._registerGrammar(idPtr!, pathPtr!)
    );
  } finally {
    module.FS.unlink(path);
  }
  if (!registered) throw new Error(`grammar ${id} did not register`);
  readyGrammars.add(id);
  listeners.forEach((listener) => listener());
}

let linking: Promise<unknown> = Promise.resolve();

function registerInTurn(
  module: HighlighterModule,
  id: string,
  base64: string
): Promise<void> {
  const registered = linking.then(() => registerGrammar(module, id, base64));
  linking = registered.catch(() => {});
  return registered;
}

function loadGrammar(id: string): Promise<void> {
  return (
    loadModule()
      .then((module) => {
        let load = grammarLoads.get(id);
        if (!load) {
          load = install(
            GRAMMAR_LOADERS[id]!,
            ({ default: base64 }) => registerInTurn(module, id, base64),
            () => grammarLoads.delete(id)
          );
          grammarLoads.set(id, load);
        }
        return load;
      })
      // Highlighting is decoration: a failed load leaves code plain.
      .catch(() => {})
  );
}

/** Loads the highlighter and the grammar for `language`, then re-renders. */
export function prepareHighlighting(language: string): Promise<void> {
  const id = grammarIdFor(language);
  return id ? loadGrammar(id) : Promise.resolve();
}

// The module is built without exception catching, so a C++ throw or a failed
// allocation aborts it for good. Colored blocks keep their tokens until their
// code changes; the rest stay plain.
function stopHighlighting() {
  loadedModule = null;
  modulePromise = Promise.reject(new Error('the highlighter aborted'));
  modulePromise.catch(() => {});
}

function highlight(code: string, language: string): HighlightTokens | null {
  const module = loadedModule;
  if (!module) return null;
  // A UTF-16 unit is at least one UTF-8 byte, so this code is past the cap and
  // would only grow the module's memory to be copied in.
  if (code.length > module._maxHighlightBytes()) return new Uint32Array(0);
  try {
    return withStrings(module, [code, language], ([codePtr, langPtr]) => {
      const at = module._highlight(codePtr!, langPtr!) / 4;
      const length = module.HEAPU32[at]! * 3;
      return module.HEAPU32.slice(at + 1, at + 1 + length);
    });
  } catch {
    stopHighlighting();
    return null;
  }
}

/** Tokens for `code` when its grammar is loaded; otherwise loads it and returns null. */
export function highlightOrLoad(
  code: string,
  language: string
): HighlightTokens | null {
  const id =
    code !== '' && typeof WebAssembly !== 'undefined'
      ? grammarIdFor(language)
      : undefined;
  if (id === undefined) return null;
  if (readyGrammars.has(id)) return highlight(code, language);
  loadGrammar(id);
  return null;
}

/**
 * Tokens for a code block, or null until its grammar loads. A block a stream is
 * still writing (`open`) loads its grammar but stays plain until its closing
 * fence arrives. An empty block loads nothing, so a fence whose
 * language is still streaming in (`java` before `javascript`) fetches no wrong
 * grammar.
 */
export function useHighlightTokens(
  code: string,
  language: string | undefined,
  enabled: boolean,
  open: boolean
): HighlightTokens | null {
  const id =
    enabled && language && code !== '' && typeof WebAssembly !== 'undefined'
      ? grammarIdFor(language)
      : undefined;
  const ready = useSyncExternalStore(
    subscribe,
    () => id !== undefined && readyGrammars.has(id),
    () => false
  );
  useEffect(() => {
    if (id !== undefined) loadGrammar(id);
  }, [id, code]);
  return useMemo(
    () => (ready && !open ? highlight(code, language!) : null),
    [ready, open, code, language]
  );
}

/**
 * The block `ast` ends with when it is a code block, at any depth (in a quote
 * or a list item): the one a stream still inside its fence is writing.
 */
export function trailingCodeBlock(ast: ASTNode): ASTNode | undefined {
  let node: ASTNode | undefined = ast;
  while (node && node.type !== 'CodeBlock') {
    node = node.children?.[node.children.length - 1];
  }
  return node;
}
