#!/usr/bin/env node
/*
 * Checks the committed WASM bundle against the same golden AST dump that
 * scripts/test-core-parser.sh records for the host-compiled parser.
 *
 * packages/react-native-enriched-markdown/src/web/wasm/md4c.js is a build
 * artifact: nothing rebuilds it on install, prepare or prepack, so a change to
 * packages/core/cpp reaches native immediately and web only once someone runs
 * `yarn build:wasm`. It had been behind by a release cycle and a feature
 * (#765's video blocks) before anyone noticed. Comparing the bundle's own
 * output to the golden dump catches that without emscripten in CI.
 *
 * Usage:
 *   node scripts/test-web-bundle.mjs
 */
import { readFileSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const BUNDLE = join(
  REPO_ROOT,
  'packages/react-native-enriched-markdown/src/web/wasm/md4c.js'
);
const FIXTURES = join(REPO_ROOT, 'packages/core/cpp/tests/fixtures');
const GOLDEN = join(REPO_ROOT, 'packages/core/cpp/tests/golden/ast.txt');
const STREAMING_FIXTURES = join(FIXTURES, 'streaming');
const STREAMING_GOLDEN = join(
  REPO_ROOT,
  'packages/core/cpp/tests/golden/streaming.txt'
);
const STREAMING_PREFIXES_GOLDEN = join(
  REPO_ROOT,
  'packages/core/cpp/tests/golden/streaming-prefixes.txt'
);

// parseMarkdown() in md4c_wasm.cpp exposes nine of the parser's flags; isGFM
// keeps its default (true). That reaches the golden dump's three -gfm
// variants - the two -commonmark ones turn isGFM off, so they cannot be
// reproduced through this entry point.
const VARIANTS = {
  // underline, latexMath, superscript, subscript, highlight, hardSoftBreaks,
  // preserveBlankLines, admonitions, permissiveAutolinks
  'defaults-gfm': [0, 1, 0, 0, 0, 0, 0, 1, 1],
  'extensions-off-gfm': [0, 0, 0, 0, 0, 0, 0, 0, 0],
  'extensions-on-gfm': [1, 1, 1, 1, 1, 1, 1, 1, 1],
};

const STREAMING_VARIANTS = {
  'progressive': [...VARIANTS['defaults-gfm'], 0, 0, 0],
  'hidden-tables': [...VARIANTS['defaults-gfm'], 1, 0, 0],
  'hidden-code-blocks': [...VARIANTS['defaults-gfm'], 0, 1, 0],
  'hidden-media': [...VARIANTS['defaults-gfm'], 0, 0, 1],
  'extensions-off': [...VARIANTS['extensions-off-gfm'], 0, 0, 0],
  'extensions-on': [...VARIANTS['extensions-on-gfm'], 0, 0, 0],
};

function readGolden(path) {
  const lines = readFileSync(path, 'utf8').split('\n');
  const sections = new Map();
  for (let i = 0; i < lines.length - 1; i++) {
    const header = lines[i].match(/^=== (\S+) \[(\S+)\] ===$/);
    if (header) {
      sections.set(`${header[1]} [${header[2]}]`, lines[i + 1]);
    }
  }
  return sections;
}

function unfinishedDocument(file) {
  return file.replace(/\n$/, '');
}

function firstDifference(actual, expected) {
  const limit = Math.min(actual.length, expected.length);
  let at = limit;
  for (let i = 0; i < limit; i++) {
    if (actual[i] !== expected[i]) {
      at = i;
      break;
    }
  }
  const from = Math.max(0, at - 60);
  return {
    at,
    actual: actual.slice(from, at + 60),
    expected: expected.slice(from, at + 60),
  };
}

function fail(message) {
  console.error(`FAIL: ${message}`);
  console.error();
  console.error(
    'The committed bundle is a build artifact and nothing rebuilds it'
  );
  console.error('automatically. Rebuild and commit it with:');
  console.error();
  console.error('    yarn build:wasm');
  process.exit(1);
}

function prefixDigest(markdown, parse) {
  const encoder = new TextEncoder();
  let hash = 2166136261;
  let prefixes = 0;
  let end = 0;
  for (const character of markdown) {
    end += character.length;
    for (const byte of encoder.encode(`${parse(markdown.slice(0, end))}\n`)) {
      hash = Math.imul(hash ^ byte, 16777619) >>> 0;
    }
    prefixes++;
  }
  return `${prefixes} prefixes, fnv-1a ${hash.toString(16).padStart(8, '0')}`;
}

function checkReusedBlocks(fixturesDir, variants, parseStreaming) {
  let compared = 0;
  for (const fixture of readdirSync(fixturesDir).sort()) {
    if (!fixture.endsWith('.md')) continue;
    const markdown = unfinishedDocument(
      readFileSync(join(fixturesDir, fixture), 'utf8')
    );
    for (const [variant, flags] of Object.entries(variants)) {
      let previous;
      let end = 0;
      for (const character of markdown) {
        end += character.length;
        const prefix = markdown.slice(0, end);
        const result = JSON.parse(
          parseStreaming(prefix, ...flags, previous?.document ?? 0)
        );
        const reused = previous?.ast.children ?? [];
        if (result.sharedBlocks > reused.length) {
          fail(`${fixture} [${variant}] shared blocks it was not given`);
        }
        const children = [
          ...reused.slice(0, result.sharedBlocks),
          ...(result.ast.children ?? []),
        ];
        const ast =
          children.length > 0 ? { ...result.ast, children } : result.ast;
        const fresh = JSON.parse(parseStreaming(prefix, ...flags, 0));
        const joined = JSON.stringify({
          endsInsideOpenCodeFence: result.endsInsideOpenCodeFence,
          showsOnlyFinishedBlocks: result.showsOnlyFinishedBlocks,
          ast,
        });
        const expected = JSON.stringify({
          endsInsideOpenCodeFence: fresh.endsInsideOpenCodeFence,
          showsOnlyFinishedBlocks: fresh.showsOnlyFinishedBlocks,
          ast: fresh.ast,
        });
        if (joined !== expected) {
          const diff = firstDifference(joined, expected);
          console.error(
            `FAIL: ${fixture} [${variant}] after ${end} characters, at character ${diff.at}:`
          );
          console.error();
          console.error(`  reused: …${diff.actual}…`);
          console.error(`  fresh:  …${diff.expected}…`);
          console.error();
          fail('reusing the previous blocks changes the streamed AST');
        }
        previous = { document: result.document, ast };
        compared++;
      }
    }
  }
  console.log(`    ${compared} prefixes match a fresh parse`);
}

function compareWithGolden({
  fixturesDir,
  goldenPath,
  variants,
  parse,
  document = (file) => file,
}) {
  const golden = readGolden(goldenPath);
  const fixtures = readdirSync(fixturesDir)
    .filter((name) => name.endsWith('.md'))
    .sort();
  if (fixtures.length === 0) {
    fail(`no fixtures in ${fixturesDir}`);
  }

  let compared = 0;
  for (const fixture of fixtures) {
    const markdown = document(readFileSync(join(fixturesDir, fixture), 'utf8'));
    for (const [variant, flags] of Object.entries(variants)) {
      const section = `${fixture} [${variant}]`;
      const expected = golden.get(section);
      if (expected === undefined) {
        fail(
          `the golden dump has no "${section}" section. Re-record it with ` +
            './scripts/test-core-parser.sh --update, or update the variants here.'
        );
      }
      const actual = parse(markdown, ...flags);
      if (actual !== expected) {
        const diff = firstDifference(actual, expected);
        console.error(`FAIL: the bundle disagrees with the C++ parser on`);
        console.error(`      ${section}, at character ${diff.at}:`);
        console.error();
        console.error(`  bundle: …${diff.actual}…`);
        console.error(`  golden: …${diff.expected}…`);
        console.error();
        fail(`${section} does not match the golden dump`);
      }
      compared++;
    }
  }
  console.log(`    ${compared} fixture/flag combinations match`);
}

console.log('==> Loading the committed WASM bundle');
// The bundle is an ES module in a package without `"type": "module"`, so load
// it as one explicitly rather than leaning on Node's syntax detection.
const module = await import(
  `data:text/javascript;base64,${readFileSync(BUNDLE).toString('base64')}`
);
const instance = await module.default();

console.log('==> Comparing its AST against the golden dump');
compareWithGolden({
  fixturesDir: FIXTURES,
  goldenPath: GOLDEN,
  variants: VARIANTS,
  parse: instance.cwrap('parseMarkdown', 'string', [
    'string',
    ...Array(9).fill('number'),
  ]),
});

console.log(
  '==> Comparing its AST of unfinished documents against the streaming golden dump'
);
if (typeof instance._parseStreamingMarkdown !== 'function') {
  fail('the bundle has no parseStreamingMarkdown export');
}
const parseStreaming = instance.cwrap('parseStreamingMarkdown', 'string', [
  'string',
  ...Array(13).fill('number'),
]);
const parseStreamingFresh = (markdown, ...flags) =>
  parseStreaming(markdown, ...flags, 0).replace(
    /,"document":\d+,"sharedBlocks":0}$/,
    '}'
  );
compareWithGolden({
  fixturesDir: STREAMING_FIXTURES,
  goldenPath: STREAMING_GOLDEN,
  variants: STREAMING_VARIANTS,
  parse: parseStreamingFresh,
  document: unfinishedDocument,
});

console.log(
  '==> Comparing its AST of every prefix of those documents against the digests'
);
compareWithGolden({
  fixturesDir: STREAMING_FIXTURES,
  goldenPath: STREAMING_PREFIXES_GOLDEN,
  variants: STREAMING_VARIANTS,
  parse: (markdown, ...flags) =>
    prefixDigest(markdown, (prefix) => parseStreamingFresh(prefix, ...flags)),
  document: unfinishedDocument,
});

console.log(
  '==> Checking that the blocks it reuses equal a fresh parse at every prefix'
);
checkReusedBlocks(STREAMING_FIXTURES, STREAMING_VARIANTS, parseStreaming);

console.log();
console.log('PASS');
