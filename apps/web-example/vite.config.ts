import { defineConfig, defaultClientConditions, type Plugin } from 'vite';
import react from '@vitejs/plugin-react';

// The point of this app: the library must work in a plain React project with no
// React Native. In this monorepo `react-native` is still on disk (the library's
// devDependency), so a stray import would silently resolve. Fail the build
// instead.
function forbidReactNative(): Plugin {
  return {
    name: 'forbid-react-native',
    enforce: 'pre',
    resolveId(id, importer) {
      if (id === 'react-native' || id.startsWith('react-native/')) {
        this.error(
          `"${id}" imported from ${importer ?? 'unknown'}: the web build must not depend on react-native.`
        );
      }
      return null;
    },
  };
}

// `build:lib` (CI, after `yarn prepare`) bundles the published `lib/` output
// through the default export conditions, exactly as an npm consumer gets it.
// Otherwise the `source` condition maps the library to its web source, so the
// app runs without building the package first.
const fromLib = process.env.ENRICHED_MARKDOWN_FROM_LIB === '1';

export default defineConfig({
  plugins: [forbidReactNative(), react()],
  resolve: {
    conditions: fromLib
      ? [...defaultClientConditions]
      : ['source', ...defaultClientConditions],
    // The library's source sits next to its own dev copy of React; use the app's.
    dedupe: ['react', 'react-dom'],
    preserveSymlinks: fromLib,
  },
  // Linked workspace source is not a dependency to pre-bundle.
  optimizeDeps: { exclude: ['react-native-enriched-markdown'] },
});
