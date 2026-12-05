import { fixupConfigRules } from '@eslint/compat';
import { FlatCompat } from '@eslint/eslintrc';
import js from '@eslint/js';
import prettier from 'eslint-plugin-prettier';
import { defineConfig } from 'eslint/config';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const compat = new FlatCompat({
  baseDirectory: __dirname,
  recommendedConfig: js.configs.recommended,
  allConfig: js.configs.all,
});

export default defineConfig([
  {
    extends: fixupConfigRules(compat.extends('@react-native', 'prettier')),
    plugins: { prettier },
    rules: {
      'react/react-in-jsx-scope': 'off',
      'prettier/prettier': 'error',
    },
  },
  {
    // Web bundlers don't define React Native's `__DEV__`: the library reads it through `isDev`.
    files: ['packages/react-native-enriched-markdown/src/**/*.{ts,tsx}'],
    ignores: [
      'packages/react-native-enriched-markdown/src/utils/isDev.ts',
      'packages/react-native-enriched-markdown/src/**/__tests__/**',
    ],
    rules: {
      'no-restricted-globals': [
        'error',
        { name: '__DEV__', message: "Use `isDev` from 'src/utils/isDev'." },
      ],
    },
  },
  {
    // Node ES-module scripts (import.meta, top-level await): parse them as
    // modules instead of with the React Native preset's Babel settings.
    // Listed one by one until the other .mjs scripts are formatted.
    files: [
      'eslint.config.mjs',
      'scripts/add-dts-extensions.mjs',
      'scripts/check-native-types.mjs',
      'scripts/check-web-entry.mjs',
      'scripts/test-web-bundle.mjs',
    ],
    languageOptions: {
      sourceType: 'module',
      ecmaVersion: 'latest',
      parserOptions: {
        requireConfigFile: false,
        babelOptions: { babelrc: false, configFile: false },
      },
      globals: { console: 'readonly', process: 'readonly', URL: 'readonly' },
    },
  },
  {
    ignores: [
      'node_modules/',
      'packages/react-native-enriched-markdown/lib/',
      // Build output of the Vite web example; linting the minified bundle hangs
      'apps/web-example/dist/',
      // Emscripten-generated WASM glue — not human-authored
      'packages/react-native-enriched-markdown/src/web/wasm/md4c.js',
      'packages/react-native-enriched-markdown/web-highlight/*.js',
      // Standalone ESM postinstall script — not part of the library source
      'packages/react-native-enriched-markdown/postinstall.mjs',
      // Docusaurus site is a standalone yarn project with its own linting
      'docs/',
    ],
  },
]);
