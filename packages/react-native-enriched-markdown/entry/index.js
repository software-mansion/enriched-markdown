// Target of the `browser` export condition. Some React Native apps list
// `browser` in Metro's `unstable_conditionNames`, so this can also load on
// native. Metro picks platform.native.js or platform.web.js for `./platform`;
// other bundlers get platform.js, the web build.
//
// Keep `./platform` extensionless: Metro only tries platform files without an
// extension. Keep this folder out of `lib/module` and free of
// `"type": "module"`: webpack requires extensions in ES module packages. Node
// requires them everywhere, so the exports map gives it the web build directly.
export * from './platform';
export { default } from './platform';
