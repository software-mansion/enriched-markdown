#!/usr/bin/env node
// Builds web code highlighting: the native highlighter and tree-sitter as one
// emscripten main module, and each default grammar as a side module loaded on
// first use.
//
// Run from the repo root: node packages/core/cpp/wasm/build-highlight.mjs
// Needs Emscripten 7.0.1 and the grammar packages installed. CI rebuilds with
// that version and fails when the output differs from the committed files.
//
// Output, committed like md4c.js:
//   web-highlight/highlighter.js         main module, wasm inlined
//   web-highlight/<grammar>.js           one side module each, base64
//   web-highlight/package.json           marks the chunks as ES modules
//   src/web/codeHighlightGrammars.ts     lazy loaders, one import() each, and the size limits
//
// The chunks sit outside src/ and lib/, which both ship, so the package carries
// one copy. The loaders import them by package name, which resolves from src/
// and lib/module/ alike.

import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(here, '../../../..');
const highlightDir = path.join(repoRoot, 'packages/core/cpp/highlight');
const vendorDir = path.join(highlightDir, 'vendor');
const manifestPath = path.join(repoRoot, 'vendor/grammar-versions.json');
const packageDir = path.join(repoRoot, 'packages/react-native-enriched-markdown');
const packageName = JSON.parse(fs.readFileSync(path.join(packageDir, 'package.json'), 'utf8')).name;
const webDir = path.join(packageDir, 'src/web');
const outDir = path.join(packageDir, 'web-highlight');
const EMSCRIPTEN_VERSION = '7.0.1';

function fail(message) {
  throw new Error(message);
}

function checkEmscripten() {
  const result = spawnSync('emcc', ['--version'], { encoding: 'utf8' });
  const version = /\) (\d+\.\d+\.\d+)/.exec(result.stdout ?? '')?.[1];
  if (version !== EMSCRIPTEN_VERSION) {
    fail(`needs Emscripten ${EMSCRIPTEN_VERSION}, found ${version ?? 'none'}. Output from another version does not match the committed files.`);
  }
}

function run(command, args) {
  const result = spawnSync(command, args, { stdio: ['ignore', 'inherit', 'inherit'] });
  if (result.status !== 0) {
    fail(`${command} ${args.slice(-3).join(' ')} failed (status ${result.status})`);
  }
}

const identifier = (id) => id.replace(/[^A-Za-z0-9]/g, '_');

const prefixMaps = (work) => [`-ffile-prefix-map=${repoRoot}=.`, `-ffile-prefix-map=${work}=gen`];

function buildGrammar(work, id, spec) {
  const grammarDir = path.join(vendorDir, 'grammars', id);
  const ident = identifier(id);
  const genDir = path.join(work, `gen-${ident}`);
  run('node', [
    path.join(repoRoot, 'vendor/gen-registry.mjs'),
    '--vendor-dir', vendorDir, '--languages', id, '--out', genDir,
  ]);
  const languageFn = spec.function ?? `tree_sitter_${ident}`;
  const entry = path.join(genDir, 'entry.cpp');
  fs.writeFileSync(
    entry,
    '#include "generated_queries.h"\n' +
      'struct TSLanguage;\n' +
      `extern "C" const TSLanguage *${languageFn}(void);\n` +
      `extern "C" const TSLanguage *enrm_grammar_language(void) { return ${languageFn}(); }\n` +
      `extern "C" const char *enrm_grammar_query(void) { return Markdown::kHighlightsQuery_${ident}; }\n` +
      `extern "C" const char *enrm_grammar_locals(void) { return Markdown::kLocalsQuery_${ident}; }\n`
  );
  const objects = [];
  for (const name of ['parser.c', 'scanner.c']) {
    const source = path.join(grammarDir, name);
    if (!fs.existsSync(source)) continue;
    const object = path.join(work, `${ident}-${name}.o`);
    run('emcc', ['-Os', '-fPIC', ...prefixMaps(work), '-I', grammarDir, '-c', source, '-o', object]);
    objects.push(object);
  }
  const entryObject = path.join(work, `${ident}-entry.o`);
  run('em++', ['-Os', '-fPIC', '-std=c++17', ...prefixMaps(work), '-I', genDir, '-c', entry, '-o', entryObject]);
  const wasm = path.join(work, `${ident}.wasm`);
  run('emcc', [
    '-Os', '-sSIDE_MODULE=2',
    '-sEXPORTED_FUNCTIONS=_enrm_grammar_language,_enrm_grammar_query,_enrm_grammar_locals',
    ...objects, entryObject, '-o', wasm,
  ]);
  return { id, ident, wasm };
}

function sideModuleImports(grammars) {
  const names = new Set();
  for (const { wasm } of grammars) {
    const module = new WebAssembly.Module(fs.readFileSync(wasm));
    for (const entry of WebAssembly.Module.imports(module)) {
      if (entry.module === 'env' && entry.kind === 'function') names.add(entry.name);
    }
  }
  return [...names].sort();
}

function buildMain(work, libcImports) {
  const runtime = path.join(vendorDir, 'tree-sitter');
  const runtimeObject = path.join(work, 'tree-sitter.o');
  run('emcc', [
    '-Os', '-fPIC', ...prefixMaps(work), '-I', path.join(runtime, 'include'), '-I', path.join(runtime, 'src'),
    '-c', path.join(runtime, 'src/lib.c'), '-o', runtimeObject,
  ]);
  const out = path.join(work, 'highlighter.js');
  const exported = ['_registerGrammar', '_highlight', '_malloc', '_free',
    ...libcImports.map((name) => `_${name}`)];
  run('em++', [
    path.join(here, 'highlight_wasm.cpp'),
    path.join(highlightDir, 'CodeBlockHighlighter.cpp'),
    path.join(highlightDir, 'CodeBlockLanguages.cpp'),
    runtimeObject,
    '-I', highlightDir, '-I', path.join(runtime, 'include'),
    '-DENRICHED_MARKDOWN_CODE_HIGHLIGHT', '-std=c++17', '-fPIC', ...prefixMaps(work),
    // -O2, not -Os: at -Os emscripten 7 drops the __stack_pointer export every
    // side module imports, and all grammars but JSON fail to load.
    '-O2',
    '-sMAIN_MODULE=2',
    `-sEXPORTED_FUNCTIONS=${JSON.stringify([...new Set(exported)])}`,
    `-sEXPORTED_RUNTIME_METHODS=${JSON.stringify(['FS', 'loadDynamicLibrary', 'stringToNewUTF8', 'HEAPU32'])}`,
    '-sSINGLE_FILE=1', '-sENVIRONMENT=web', '-sMODULARIZE=1',
    '-sEXPORT_NAME=createHighlighterModule', '-sALLOW_MEMORY_GROWTH=1', '-sMAXIMUM_MEMORY=512MB',
    // No eval() or new Function: pages with a CSP without 'unsafe-eval' load it.
    '-sDYNAMIC_EXECUTION=0',
    '-o', out,
  ]);
  const umd =
    ';if(typeof exports==="object"&&typeof module==="object"){module.exports=createHighlighterModule;module.exports.default=createHighlighterModule}else if(typeof define==="function"&&define["amd"])define([],()=>createHighlighterModule);';
  const source = fs.readFileSync(out, 'utf8');
  if (source.split(umd).length !== 2) {
    fail('emscripten UMD footer not found in highlighter.js; update build-highlight.mjs for this emscripten version.');
  }
  return source.replace(umd, ';export default createHighlighterModule;');
}

function languageTable(grammars) {
  const source = fs.readFileSync(path.join(highlightDir, 'CodeBlockLanguages.cpp'), 'utf8');
  const size = Number(/std::array<LanguageName, (\d+)> kLanguageNames/.exec(source)?.[1]);
  const rows = [...source.matchAll(/\{"([^"]+)", "[^"]*", "([^"]*)"\}/g)];
  if (!size || rows.length !== size) {
    fail(`read ${rows.length} rows of kLanguageNames, expected ${size}; update languageTable().`);
  }
  const built = new Set(grammars.map(({ id }) => id));
  return rows.filter(([, , id]) => built.has(id)).map(([, language, id]) => [language, id]);
}

function highlightLimits() {
  const source = fs.readFileSync(path.join(highlightDir, 'CodeBlockHighlighter.hpp'), 'utf8');
  return ['kMaxHighlightBytes', 'kMaxHighlightLines'].map((name) => {
    const value = new RegExp(`constexpr size_t ${name} = ([\\du* ]+);`).exec(source)?.[1];
    if (!value) fail(`${name} not found in CodeBlockHighlighter.hpp; update highlightLimits().`);
    return value.replace(/u\b/g, '');
  });
}

async function renderLoaders(grammars, target) {
  const languages = languageTable(grammars)
    .map(([language, id]) => `  ['${language}', '${id}'],`)
    .join('\n');
  const [maxBytes, maxLines] = highlightLimits();
  const entries = grammars
    .map(({ id }) => {
      const key = /^[A-Za-z_$][\w$]*$/.test(id) ? id : `'${id}'`;
      return `  ${key}: () => import('${packageName}/web-highlight/${id}.js'),`;
    })
    .join('\n');
  const source =
    '// Generated by packages/core/cpp/wasm/build-highlight.mjs. Do not edit.\n' +
    '// One import() per grammar, each with a literal specifier, so bundlers split\n' +
    '// every grammar into its own chunk and load it only when used.\n\n' +
    'export const GRAMMAR_LOADERS: Record<string, () => Promise<{ default: string }>> = {\n' +
    `${entries}\n};\n\n` +
    '/** Lowercase fence language → grammar id, as `Markdown::canonicalGrammarId`. */\n' +
    `export const GRAMMAR_FOR_LANGUAGE = new Map<string, string>([\n${languages}\n]);\n\n` +
    `export const MAX_HIGHLIGHT_BYTES = ${maxBytes};\n` +
    `export const MAX_HIGHLIGHT_LINES = ${maxLines};\n`;
  const prettier = await import('prettier');
  const options = await prettier.resolveConfig(target);
  return prettier.format(source, { ...options, filepath: target });
}

async function main() {
  checkEmscripten();
  const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
  const defaults = Object.entries(manifest.grammars).filter(([, spec]) => spec.default);
  run('node', [path.join(repoRoot, 'vendor/vendor-grammars.mjs')]);

  const work = fs.mkdtempSync(path.join(os.tmpdir(), 'enrm-highlight-'));
  try {
    console.log('Building highlighter WASM…');
    const grammars = defaults.map(([id, spec]) => buildGrammar(work, id, spec));
    const highlighter = buildMain(work, sideModuleImports(grammars));
    const loadersPath = path.join(webDir, 'codeHighlightGrammars.ts');
    const loaders = await renderLoaders(grammars, loadersPath);

    fs.mkdirSync(outDir, { recursive: true });
    for (const entry of fs.readdirSync(outDir, { withFileTypes: true })) {
      if (entry.isFile() && entry.name !== 'highlighter.d.ts') {
        fs.rmSync(path.join(outDir, entry.name));
      }
    }
    fs.writeFileSync(path.join(outDir, 'highlighter.js'), highlighter);
    fs.writeFileSync(path.join(outDir, 'package.json'), '{ "type": "module" }\n');
    for (const { id, wasm } of grammars) {
      const base64 = fs.readFileSync(wasm).toString('base64');
      fs.writeFileSync(
        path.join(outDir, `${id}.js`),
        `// Generated by packages/core/cpp/wasm/build-highlight.mjs. Do not edit.\nexport default '${base64}';\n`
      );
      fs.writeFileSync(
        path.join(outDir, `${id}.d.ts`),
        '// Generated by packages/core/cpp/wasm/build-highlight.mjs. Do not edit.\n' +
          '/** The grammar side module, base64. */\ndeclare const grammar: string;\nexport default grammar;\n'
      );
    }
    fs.writeFileSync(loadersPath, loaders);
    console.log(`Done → ${path.relative(repoRoot, outDir)} (${grammars.length} grammars)`);
  } finally {
    fs.rmSync(work, { recursive: true, force: true });
  }
}

main().catch((error) => {
  console.error(`build-highlight: ${error.message}`);
  process.exitCode = 1;
});
