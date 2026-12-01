import path from 'node:path';
import ts from 'typescript';
import type * as Codegen from '../src/EnrichedMarkdownTextInputNativeComponent';
import type * as Shared from '../src/types/sharedInputTypes';

// Compile-time: the public input event types (declared without react-native,
// so web can export them) must stay identical to the codegen payloads native
// actually sends. `yarn typecheck` fails here if either side drifts.
type Same<A, B> = [A] extends [B] ? ([B] extends [A] ? true : false) : false;
const inSync: [
  Same<Codegen.OnKeyPressEvent, Shared.OnKeyPressEvent>,
  Same<Codegen.OnLinkDetected, Shared.OnLinkDetected>,
  Same<Codegen.OnStartMentionEvent, Shared.OnStartMentionEvent>,
  Same<Codegen.OnChangeMentionEvent, Shared.OnChangeMentionEvent>,
  Same<Codegen.OnEndMentionEvent, Shared.OnEndMentionEvent>,
] = [true, true, true, true, true];

function exportNames(entry: string, valuesOnly = false): string[] {
  const program = ts.createProgram([entry], {
    jsx: ts.JsxEmit.ReactJSX,
    module: ts.ModuleKind.ESNext,
    moduleResolution: ts.ModuleResolutionKind.Bundler,
    skipLibCheck: true,
    noEmit: true,
  });
  const checker = program.getTypeChecker();
  const moduleSymbol = checker.getSymbolAtLocation(
    program.getSourceFile(entry)!
  )!;
  return checker
    .getExportsOfModule(moduleSymbol)
    .filter((symbol) => {
      if (!valuesOnly) return true;
      // TypeScript symbol flags are bit sets.
      const isAlias = (symbol.flags & ts.SymbolFlags.Alias) !== 0; // eslint-disable-line no-bitwise
      const target = isAlias ? checker.getAliasedSymbol(symbol) : symbol;
      return (target.flags & ts.SymbolFlags.Value) !== 0; // eslint-disable-line no-bitwise
    })
    .map((symbol) => symbol.name)
    .sort();
}

it('keeps the codegen and shared input event types in sync', () => {
  expect(inSync.every(Boolean)).toBe(true);
});

// The package's default export condition is the web entry, so a React Native
// project whose TypeScript lacks the `react-native` condition type-checks
// against it. Both entries therefore export the same names.
it('exports the same names from the native and web entries', () => {
  const src = path.join(__dirname, '..', 'src');
  const native = exportNames(path.join(src, 'index.tsx'));
  const web = exportNames(path.join(src, 'index.web.tsx'));
  expect(web.filter((name) => !native.includes(name))).toEqual([]);
  expect(native.filter((name) => !web.includes(name))).toEqual([]);
}, 60000);

// `react-native-enriched-markdown/jest` stands in for the package in tests, so
// it must provide every runtime value the native entry exports.
it('mocks every runtime export of the native entry', () => {
  const src = path.join(__dirname, '..', 'src');
  const native = exportNames(path.join(src, 'index.tsx'), true);
  const mock = exportNames(path.join(src, 'jest', 'index.tsx'), true);
  expect(native.filter((name) => !mock.includes(name))).toEqual([]);
}, 60000);
