import { useEffect, useMemo, type CSSProperties } from 'react';
import type { KaTeXInstance } from '../katex';
import type { ElementRef } from '../streamingAnimator';
import type { LatexErrorEvent } from '../../types/events';
import { isDev } from '../../utils/isDev';

let warnedMissingKaTeX = false;

interface KaTeXRendererProps {
  content: string;
  katex: KaTeXInstance | null;
  displayMode: boolean;
  style: CSSProperties;
  elementRef?: ElementRef;
  onError?: (event: LatexErrorEvent) => void;
}

interface Rendered {
  html: string | null;
  failure: { message: string | undefined } | null;
}

function errorMessage(error: unknown): string | undefined {
  const { message, rawMessage } = (error ?? {}) as {
    message?: unknown;
    rawMessage?: unknown;
  };
  return [rawMessage, message].find(
    (text): text is string => typeof text === 'string' && text !== ''
  );
}

function renderMath(
  katex: KaTeXInstance,
  content: string,
  displayMode: boolean
): Rendered {
  // KaTeX draws a refused command instead of throwing; `trust` is where it shows.
  const refused: string[] = [];
  const options = {
    output: 'mathml',
    displayMode,
    trust: ({ command }: { command: string }) => {
      refused.push(command);
      return false;
    },
  } as const;
  try {
    const html = katex.renderToString(content, {
      ...options,
      throwOnError: true,
    });
    const failure =
      refused.length > 0
        ? { message: `Untrusted command: ${refused[0]}` }
        : null;
    return { html, failure };
  } catch (error) {
    let html: string | null = null;
    try {
      html = katex.renderToString(content, { ...options, throwOnError: false });
    } catch {}
    return { html, failure: { message: errorMessage(error) } };
  }
}

export function KaTeXRenderer({
  content,
  katex,
  displayMode,
  style,
  elementRef,
  onError,
}: KaTeXRendererProps) {
  const delimiter = displayMode ? '$$' : '$';

  const rendered = useMemo(
    () => (katex ? renderMath(katex, content, displayMode) : null),
    [katex, content, displayMode]
  );
  const html = rendered?.html ?? null;
  const failure = rendered?.failure ?? null;

  useEffect(() => {
    if (!failure || !onError) return;
    onError({ source: content, message: failure.message, displayMode });
  }, [failure, onError, content, displayMode]);

  useEffect(() => {
    if (katex || !isDev || warnedMissingKaTeX) return;
    warnedMissingKaTeX = true;
    console.warn(
      '[EnrichedMarkdownText] LaTeX math is shown as source because KaTeX is not available. ' +
        "Install `katex` and call `registerKaTeX(katex)` from 'react-native-enriched-markdown' once at startup, " +
        'or set `md4cFlags={{ latexMath: false }}` to treat dollar signs as text.'
    );
  }, [katex]);

  const displayStyle = displayMode
    ? { ...style, display: 'block' as const, whiteSpace: 'pre-wrap' as const }
    : style;

  if (!html) {
    return (
      <span
        ref={elementRef}
        role="math"
        aria-label={content}
        style={displayStyle}
      >
        {`${delimiter}${content}${delimiter}`}
      </span>
    );
  }

  return (
    <span
      ref={elementRef}
      role="math"
      aria-label={content}
      style={displayStyle}
      dangerouslySetInnerHTML={{ __html: html }}
    />
  );
}
