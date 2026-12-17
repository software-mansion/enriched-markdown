import type { ColorNormalizer } from './styleUtils';
import type { MarkdownStyle } from './types/MarkdownStyle';
import type { CodeBlockSyntaxColorsInternal } from './types/MarkdownStyleInternal';

export type SyntaxToken = keyof CodeBlockSyntaxColorsInternal;
type SyntaxColors = NonNullable<MarkdownStyle['codeBlock']>['syntaxColors'];

// GitHub-dark syntax palette (Primer prettylights), tuned for the dark code
// block background (#1F2937). It is the single source of truth for per-token
// code colors: native and web read these resolved values and hold no default
// of their own. A `null` token takes the code block's own color.
export const SYNTAX_COLOR_DEFAULTS: Record<SyntaxToken, string | null> = {
  keyword: '#FF7B72',
  operatorColor: null,
  punctuation: null,
  string: '#A5D6FF',
  number: '#79C0FF',
  constant: '#79C0FF',
  comment: '#8B949E',
  function: '#D2A8FF',
  type: '#FFA657',
  variable: null,
  property: '#79C0FF',
  tag: '#7EE787',
  attribute: '#79C0FF',
  embedded: null,
};

// The public API exposes `operator`, but the internal/native token is named
// `operatorColor` because `operator` is a reserved word in the generated C++
// struct.
export const publicKey = (token: SyntaxToken) =>
  token === 'operatorColor' ? 'operator' : token;

// Every token's color: the user's when valid, else the default, which for the
// inheriting tokens is `codeBlockColor`.
export function resolveSyntaxColors<Color>(
  user: SyntaxColors,
  codeBlockColor: Color,
  normalizeColor: ColorNormalizer<Color>
): Record<SyntaxToken, Color> {
  const given = user as Record<string, unknown> | undefined;
  const result = {} as Record<SyntaxToken, Color>;
  for (const token of Object.keys(SYNTAX_COLOR_DEFAULTS) as SyntaxToken[]) {
    const value = given?.[publicKey(token)];
    const fallback = SYNTAX_COLOR_DEFAULTS[token];
    result[token] =
      (typeof value === 'string' ? normalizeColor(value) : undefined) ??
      (fallback === null
        ? codeBlockColor
        : (normalizeColor(fallback) as Color));
  }
  return result;
}
