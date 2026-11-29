#!/usr/bin/env node
/*
 * Adds file extensions to the relative imports of the emitted declarations.
 *
 * `lib/typescript` is `"type": "module"`, and TypeScript's node16/nodenext
 * resolution requires ESM imports to name a file, so `from './foo'` fails
 * there (TS2834) while `from './foo.js'` resolves to `foo.d.ts` under every
 * resolution mode. tsc keeps specifiers as written in the source, which uses
 * extensionless imports for Metro, so they are rewritten after the build.
 *
 * tsc also never copies hand-written `.d.ts` files (such as the one for the
 * emscripten glue), so an import of one would point at nothing; with a source
 * dir given, such files are copied next to the emitted declarations.
 *
 * Usage: node scripts/add-dts-extensions.mjs <declarations dir> [<source dir>]
 */
import {
  copyFileSync,
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  statSync,
  writeFileSync,
} from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';

const root = resolve(process.argv[2] ?? '');
const sourceRoot = process.argv[3] ? resolve(process.argv[3]) : null;
if (!process.argv[2] || !existsSync(root)) {
  console.error(
    'usage: add-dts-extensions.mjs <declarations dir> [<source dir>]'
  );
  process.exit(1);
}

/** Copies a hand-written `<base>.d.ts` from the source tree; true when found. */
function copyHandWritten(base) {
  if (!sourceRoot) return false;
  const source = join(sourceRoot, `${relative(root, base)}.d.ts`);
  if (!isFile(source)) return false;
  mkdirSync(dirname(`${base}.d.ts`), { recursive: true });
  copyFileSync(source, `${base}.d.ts`);
  console.log(`add-dts-extensions: copied ${relative(process.cwd(), source)}`);
  return true;
}

const SPECIFIER =
  /(\bfrom\s*|\bimport\s*\(\s*|\bimport\s+|\bexport\s*\*\s*from\s*)(['"])(\.{1,2}\/[^'"]*)\2/g;
const isFile = (file) => existsSync(file) && statSync(file).isFile();

function declarationFiles(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) return declarationFiles(path);
    return entry.name.endsWith('.d.ts') ? [path] : [];
  });
}

let rewritten = 0;
const unresolved = [];
for (const file of declarationFiles(root)) {
  const source = readFileSync(file, 'utf8');
  const output = source.replace(SPECIFIER, (match, lead, quote, specifier) => {
    if (/\.(js|mjs|cjs|json)$/.test(specifier)) return match;
    const base = resolve(dirname(file), specifier);
    let target;
    if (isFile(`${base}.d.ts`) || copyHandWritten(base))
      target = `${specifier}.js`;
    else if (isFile(join(base, 'index.d.ts')))
      target = `${specifier.replace(/\/$/, '')}/index.js`;
    if (!target) {
      unresolved.push(`${relative(root, file)}: ${specifier}`);
      return match;
    }
    rewritten += 1;
    return `${lead}${quote}${target}${quote}`;
  });
  if (output !== source) writeFileSync(file, output);
}

if (unresolved.length) {
  console.error(
    `cannot resolve ${unresolved.length} import(s):\n  ${unresolved.join('\n  ')}`
  );
  process.exit(1);
}
console.log(
  `add-dts-extensions: ${rewritten} relative import(s) now name their file`
);
