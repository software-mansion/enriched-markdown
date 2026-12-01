import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import katex from 'katex';
import 'katex/dist/katex.min.css';
import { registerKaTeX } from 'react-native-enriched-markdown';
import { App } from './App';

// Strict-ESM bundlers can't auto-detect the optional `katex` peer; hand it over
// once, at startup.
registerKaTeX(katex);

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>
);
