import type { ASTNode } from './types';
import type { Md4cModule } from './wasm/md4c';
import type { Md4cFlags } from '../types/MarkdownStyle';
import type { StreamingConfig } from '../types/sharedTextProps';

type FlagArguments = [
  underline: number,
  latexMath: number,
  superscript: number,
  subscript: number,
  highlight: number,
  hardSoftBreaks: number,
  preserveBlankLines: number,
  admonitions: number,
  permissiveAutolinks: number,
];

type ParseFn = (markdown: string, ...flags: FlagArguments) => string;

type StreamingParseFn = (
  markdown: string,
  ...args: [
    ...flags: FlagArguments,
    hideTables: number,
    hideCodeBlocks: number,
    hideMedia: number,
    previousDocument: number,
  ]
) => string;

/**
 * Parser options accepted by the web bridge: the public {@link Md4cFlags} plus
 * the flags the WASM parser understands but the component API does not expose.
 *
 * `permissiveAutolinks` has to stay settable because the two web call sites
 * want opposite values. The display component omits it and relies on the
 * `true` default, which is what renders bare URLs as links and matches the
 * native parsers, where the flag defaults on at every layer. The input editor
 * forces it off so its own autolink layer owns bare URLs. It is kept off
 * `Md4cFlags` rather than exposed because a public prop would be silently
 * ignored on iOS and Android, neither of which forwards it to its parser.
 */
export type WebMd4cFlags = Md4cFlags & {
  /**
   * Autolink bare URLs and e-mail addresses without angle brackets.
   * When disabled, only explicit `[text](url)` and `<url>` links are parsed.
   * @default true
   */
  permissiveAutolinks?: boolean;
};

// Caching the Promise (not the resolved value) means concurrent callers share
// a single WASM initialization — no duplicate loading.
let parserPromise: Promise<ParseFn> | null = null;
// Set once the WASM is up, so later parses can run synchronously in render.
let loadedParser: ParseFn | null = null;
let loadedStreamingParser: StreamingParseFn | null = null;
// The module the parser came from, for the exports that are not the parser
// (the input's markdown import and export).
let loadedModule: Md4cModule | null = null;
const parserReadyListeners = new Set<() => void>();

// SINGLE_FILE=1 inlines the WASM binary as base64 inside md4c.js, so no
// network fetch is needed — only a one-time decode + compile on first call.
function initializeParser(): Promise<ParseFn> {
  if (!parserPromise) {
    // Full specifier: the build leaves dynamic imports as written, and strict-ESM
    // bundlers (webpack, Node) do not add the extension.
    parserPromise = import('./wasm/md4c.js')
      .then((module) => module.default())
      .then((wasmModule) => {
        loadedModule = wasmModule;
        loadedStreamingParser = wasmModule.cwrap(
          'parseStreamingMarkdown',
          'string',
          ['string', ...Array<string>(13).fill('number')]
        ) as StreamingParseFn;
        return wasmModule.cwrap('parseMarkdown', 'string', [
          'string',
          'number',
          'number',
          'number',
          'number',
          'number',
          'number',
          'number',
          'number',
          'number',
        ]);
      })
      .then((wrapped) => {
        const parse = wrapped as ParseFn;
        loadedParser = parse;
        parserReadyListeners.forEach((listener) => listener());
        return parse;
      })
      .catch((error) => {
        parserPromise = null;
        throw error;
      }) as Promise<ParseFn>;
  }
  return parserPromise;
}

/** Starts the WASM load, or retries one that failed. */
export function loadParser(): Promise<void> {
  return initializeParser().then(() => {});
}

/** Whether {@link parseMarkdownSync} can run. */
export function isParserReady(): boolean {
  return loadedParser !== null;
}

/** The loaded WASM module, or null until {@link isParserReady}. */
export function getLoadedModule(): Md4cModule | null {
  return loadedParser === null ? null : loadedModule;
}

let languageName: ((language: string) => string) | null = null;

export function displayLanguageName(language: string): string {
  if (!loadedParser || !loadedModule) return '';
  languageName ??= loadedModule.cwrap('displayLanguageName', 'string', [
    'string',
  ]) as (language: string) => string;
  return languageName(language);
}

/** Calls `listener` once the WASM load finishes. */
export function subscribeParserReady(listener: () => void): () => void {
  parserReadyListeners.add(listener);
  return () => {
    parserReadyListeners.delete(listener);
  };
}

// Starts the WASM load ahead of the first parse, so that parse settles in
// microtasks. Skipped without a `window` (SSR), where no editor will mount.
export function preloadParser(): Promise<void> {
  if (typeof window === 'undefined') {
    return Promise.resolve();
  }
  // A failure is left to the first real parse, which retries the load.
  return loadParser().catch(() => {});
}

function isASTNode(value: unknown): value is ASTNode {
  return (
    typeof value === 'object' &&
    value !== null &&
    'type' in value &&
    typeof (value as ASTNode).type === 'string'
  );
}

export async function parseMarkdown(
  markdown: string,
  flags: WebMd4cFlags = {}
): Promise<ASTNode> {
  return runParser(await initializeParser(), markdown, flags);
}

/**
 * Parses without waiting, for callers that render the result in the same
 * pass. Throws when the WASM has not loaded yet: check {@link isParserReady}.
 */
export function parseMarkdownSync(
  markdown: string,
  flags: WebMd4cFlags = {}
): ASTNode {
  if (!loadedParser) {
    throw new Error('WASM parser is not loaded');
  }
  return runParser(loadedParser, markdown, flags);
}

export type StreamingBlockModes = Pick<
  StreamingConfig,
  'tableMode' | 'codeBlockMode' | 'mediaMode'
>;

export interface StreamingParseResult {
  ast: ASTNode;
  endsInsideOpenCodeFence: boolean;
  showsOnlyFinishedBlocks: boolean;
  document: number;
  sharedBlocks: number;
}

export function parseStreamingMarkdownSync(
  markdown: string,
  flags: WebMd4cFlags = {},
  { tableMode, codeBlockMode, mediaMode }: StreamingBlockModes = {},
  previous?: StreamingParseResult
): StreamingParseResult {
  if (!loadedStreamingParser) {
    throw new Error('WASM parser is not loaded');
  }
  const result: unknown = JSON.parse(
    loadedStreamingParser(
      markdown,
      ...flagArguments(flags),
      tableMode === 'hidden' ? 1 : 0,
      codeBlockMode === 'hidden' ? 1 : 0,
      mediaMode === 'hidden' ? 1 : 0,
      previous?.document ?? 0
    )
  );
  if (
    typeof result !== 'object' ||
    result === null ||
    !('ast' in result) ||
    !isASTNode(result.ast) ||
    !('document' in result) ||
    typeof result.document !== 'number' ||
    !('sharedBlocks' in result) ||
    typeof result.sharedBlocks !== 'number'
  ) {
    throw new Error('WASM parser returned invalid AST');
  }
  const reused = previous?.ast.children ?? [];
  if (result.sharedBlocks > reused.length) {
    throw new Error('WASM parser shared blocks it was not given');
  }
  const children = [
    ...reused.slice(0, result.sharedBlocks),
    ...(result.ast.children ?? []),
  ];
  return {
    ast: children.length > 0 ? { ...result.ast, children } : result.ast,
    endsInsideOpenCodeFence:
      'endsInsideOpenCodeFence' in result &&
      result.endsInsideOpenCodeFence === true,
    showsOnlyFinishedBlocks:
      'showsOnlyFinishedBlocks' in result &&
      result.showsOnlyFinishedBlocks === true,
    document: result.document,
    sharedBlocks: result.sharedBlocks,
  };
}

function flagArguments({
  underline = false,
  latexMath = true,
  superscript = false,
  subscript = false,
  highlight = false,
  hardSoftBreaks = false,
  preserveBlankLines = false,
  admonitions = true,
  permissiveAutolinks = true,
}: WebMd4cFlags): FlagArguments {
  return [
    underline ? 1 : 0,
    latexMath ? 1 : 0,
    superscript ? 1 : 0,
    subscript ? 1 : 0,
    highlight ? 1 : 0,
    hardSoftBreaks ? 1 : 0,
    preserveBlankLines ? 1 : 0,
    admonitions ? 1 : 0,
    permissiveAutolinks ? 1 : 0,
  ];
}

function runParser(
  parse: ParseFn,
  markdown: string,
  flags: WebMd4cFlags
): ASTNode {
  const result: unknown = JSON.parse(parse(markdown, ...flagArguments(flags)));

  if (!isASTNode(result)) {
    throw new Error('WASM parser returned invalid AST');
  }

  return result;
}
