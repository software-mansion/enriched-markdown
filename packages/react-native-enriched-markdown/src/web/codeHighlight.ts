import { useEffect, useMemo, useSyncExternalStore } from 'react';
import {
  GRAMMAR_FOR_LANGUAGE,
  GRAMMAR_LOADERS,
  MAX_HIGHLIGHT_BYTES,
  MAX_HIGHLIGHT_LINES,
} from './codeHighlightGrammars';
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
const readyGrammars = new Map<string, number>();
let registrations = 0;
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

export interface CodeHighlightConfig {
  /** @default true */
  enableCodeHighlight?: boolean;
  /** Grammar ids, as in `package.json`. Omit for every default language. */
  codeHighlightLanguages?: string[];
}

let allowedGrammars: ReadonlySet<string> | null = null;
const getAllowedGrammars = () => allowedGrammars;

/**
 * Turns web code highlighting off, or limits it to some languages, as the
 * `enriched-markdown` keys of the app's `package.json` do natively. Call it
 * once at startup. Components already on screen re-render with it.
 */
export function configureCodeHighlight({
  enableCodeHighlight = true,
  codeHighlightLanguages,
}: CodeHighlightConfig): void {
  allowedGrammars =
    enableCodeHighlight && !codeHighlightLanguages
      ? null
      : new Set(enableCodeHighlight ? codeHighlightLanguages : []);
  listeners.forEach((listener) => listener());
}

function grammarIdFor(language: string): string | undefined {
  const id = GRAMMAR_FOR_LANGUAGE.get(language.toLowerCase());
  return id !== undefined && (allowedGrammars?.has(id) ?? true)
    ? id
    : undefined;
}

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
  if (module !== loadedModule) return;
  readyGrammars.set(id, ++registrations);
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
        if (module !== loadedModule) return loadGrammar(id);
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

const abortedBlocks: string[] = [];

// The module is built without exception catching, so a C++ throw or a failed
// allocation aborts it for good. A new module loads the same grammars, colored
// blocks keep their tokens, and the block that aborted it stays plain, also as
// it grows.
function restartHighlighting() {
  const ids = [...grammarLoads.keys()];
  loadedModule = null;
  modulePromise = null;
  grammarLoads.clear();
  ids.forEach((id) => loadGrammar(id));
}

function highlight(code: string, language: string): HighlightTokens | null {
  const module = loadedModule;
  const block = `${language}\n${code}`;
  if (!module || abortedBlocks.some((aborted) => block.startsWith(aborted))) {
    return null;
  }
  try {
    return withStrings(module, [code, language], ([codePtr, langPtr]) => {
      const at = module._highlight(codePtr!, langPtr!) / 4;
      const length = module.HEAPU32[at]! * 3;
      return module.HEAPU32.slice(at + 1, at + 1 + length);
    });
  } catch {
    abortedBlocks.push(block);
    restartHighlighting();
    return null;
  }
}

// A UTF-16 unit is at least one UTF-8 byte, so a longer string is past the cap.
function withinHighlightLimits(code: string): boolean {
  return (
    code.length <= MAX_HIGHLIGHT_BYTES &&
    new TextEncoder().encode(code).length <= MAX_HIGHLIGHT_BYTES &&
    code.split('\n', MAX_HIGHLIGHT_LINES + 1).length <= MAX_HIGHLIGHT_LINES
  );
}

function highlightableGrammar(
  code: string,
  language: string
): string | undefined {
  return code !== '' &&
    typeof WebAssembly !== 'undefined' &&
    withinHighlightLimits(code)
    ? grammarIdFor(language)
    : undefined;
}

/** Tokens for `code` when its grammar is loaded; otherwise loads it and returns null. */
export function highlightOrLoad(
  code: string,
  language: string
): HighlightTokens | null {
  const id = highlightableGrammar(code, language);
  if (id === undefined) return null;
  if (readyGrammars.has(id)) return highlight(code, language);
  loadGrammar(id);
  return null;
}

/**
 * Tokens for a code block, or null until its grammar loads. A block a stream is
 * still writing (`open`) loads its grammar but stays plain until its closing
 * fence arrives. Code past the size caps loads nothing and stays plain. An
 * empty block loads nothing either, so a fence whose
 * language is still streaming in (`java` before `javascript`) fetches no wrong
 * grammar.
 */
export function useHighlightTokens(
  code: string,
  language: string | undefined,
  enabled: boolean,
  open: boolean
): HighlightTokens | null {
  useSyncExternalStore(subscribe, getAllowedGrammars, getAllowedGrammars);
  const id =
    enabled && language ? highlightableGrammar(code, language) : undefined;
  const ready = useSyncExternalStore(
    subscribe,
    () => (id === undefined ? 0 : (readyGrammars.get(id) ?? 0)),
    () => 0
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
