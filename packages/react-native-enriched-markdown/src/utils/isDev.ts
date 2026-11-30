// Module-scoped so it shadows Node's typings: in a browser bundle `process` is
// usually only a build-time placeholder (see below).
declare const process: { env: { NODE_ENV?: string } };

function readIsDev(): boolean {
  // `__DEV__` is a React Native global (Metro, the React Native Jest preset).
  // Web bundlers don't define it, so a bare read would throw there; read it
  // through this constant instead (lint enforces it).
  if (typeof __DEV__ !== 'undefined') return __DEV__;
  // Web bundlers (Vite, webpack, Next.js, esbuild) replace
  // `process.env.NODE_ENV` with a string literal at build time.
  try {
    return process.env.NODE_ENV !== 'production';
  } catch {
    // Neither is defined: treat the build as production.
    return false;
  }
}

export const isDev = readIsDev();
