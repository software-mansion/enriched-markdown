// The library's web build renders LaTeX math through KaTeX (`renderToString`).
// webpack bundles the library's ESM build strictly, so it can't find the
// optional `katex` peer on its own: hand it over once here, before any example
// renders, exactly as the web-support guide tells users to.
//
// Loading KaTeX's stylesheet globally makes its output render with the correct
// fonts/metrics; the font files are only fetched by the browser on pages that
// actually contain math, so this is cheap on pages without it.
import katex from 'katex';
import 'katex/dist/katex.min.css';
import { registerKaTeX } from 'react-native-enriched-markdown';

registerKaTeX(katex);
