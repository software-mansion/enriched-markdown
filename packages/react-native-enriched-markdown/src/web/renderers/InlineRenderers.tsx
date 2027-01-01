import { useCallback, useContext, useEffect, useMemo, useState } from 'react';
import type { CSSProperties, KeyboardEvent, MouseEvent } from 'react';
import type { ASTNode, RendererProps, RendererMap } from '../types';
import { extractNodeText, hasNonImageContent } from '../utils';
import { KaTeXRenderer } from './KaTeXRenderer';
import {
  ConcealedSpoilerContext,
  ImageOnlySpoilerContext,
  InsideLinkContext,
  SpoilerParticlesContext,
} from './ConcealedSpoilerContext';
import {
  linkPillIconStyle,
  linkPillLabelStyle,
  linkPillStyle,
  linkStyleForUrl,
  linkStyleForVariant,
} from '../styles';
import { iconRetryDelay, linkPillFor, markIconFailed } from '../linkPills';
import {
  ENRM_SPOILER_CLASS,
  ENRM_SPOILER_CONTENT_CLASS,
} from '../globalStyles';
import { SpoilerParticles, useSpoilerParticles } from './SpoilerParticles';

function TextRenderer({ node }: RendererProps) {
  return <>{node.content ?? ''}</>;
}

function LineBreakRenderer(_props: RendererProps) {
  return <br />;
}

function SoftBreakRenderer(_props: RendererProps) {
  return <> </>;
}

function StrongRenderer({ node, styles, renderChildren }: RendererProps) {
  return <strong style={styles.strong}>{renderChildren(node)}</strong>;
}

function EmphasisRenderer({ node, styles, renderChildren }: RendererProps) {
  return <em style={styles.emphasis}>{renderChildren(node)}</em>;
}

function StrikethroughRenderer({
  node,
  styles,
  renderChildren,
}: RendererProps) {
  return <s style={styles.strikethrough}>{renderChildren(node)}</s>;
}

function UnderlineRenderer({ node, styles, renderChildren }: RendererProps) {
  return <u style={styles.underline}>{renderChildren(node)}</u>;
}

function SuperscriptRenderer({ node, styles, renderChildren }: RendererProps) {
  return <sup style={styles.superscript}>{renderChildren(node)}</sup>;
}

function SubscriptRenderer({ node, styles, renderChildren }: RendererProps) {
  return <sub style={styles.subscript}>{renderChildren(node)}</sub>;
}

function HighlightRenderer({ node, styles, renderChildren }: RendererProps) {
  return <mark style={styles.highlight}>{renderChildren(node)}</mark>;
}

const CONCEALED_CONTENT_STYLE: CSSProperties = { opacity: 0 };

const PARTICLES_HOST_STYLE: CSSProperties = { position: 'relative' };

function SpoilerRenderer({
  node,
  style,
  styles,
  capabilities,
  renderChildren,
}: RendererProps) {
  const isAncestorConcealed = useContext(ConcealedSpoilerContext);
  const [particlesOn, fallBackToSolid] = useSpoilerParticles(
    capabilities.spoilerOverlay
  );
  const parentParticles = useContext(SpoilerParticlesContext);
  const text = extractNodeText(node);
  const [isRevealed, setIsRevealed] = useState(false);
  const [seenText, setSeenText] = useState(text);
  if (seenText !== text) {
    setSeenText(text);
    setIsRevealed(false);
  }

  const handleClick = (event: MouseEvent) => {
    event.preventDefault();
    event.stopPropagation();
    if (window.getSelection()?.isCollapsed === false) return;
    setIsRevealed(true);
  };

  const handleKeyDown = (event: KeyboardEvent) => {
    if (event.key !== 'Enter' && event.key !== ' ') return;
    event.preventDefault();
    event.stopPropagation();
    setIsRevealed(true);
    if (event.currentTarget instanceof HTMLElement) {
      event.currentTarget.closest('a')?.focus();
    }
  };

  const handleContextMenu = (event: MouseEvent) => {
    event.stopPropagation();
  };

  const isActive = !isRevealed && !isAncestorConcealed;
  const isImageOnly = !hasNonImageContent(node);
  const hasParticles = particlesOn && !isImageOnly;
  const covered =
    (parentParticles?.covered ?? false) || (hasParticles && !isRevealed);
  const particlesContext = useMemo(
    () => (particlesOn ? { onUnavailable: fallBackToSolid, covered } : null),
    [particlesOn, fallBackToSolid, covered]
  );
  const baseCoverStyle = isRevealed
    ? styles.spoilerRevealed
    : isImageOnly || hasParticles
      ? { ...styles.spoilerRevealed, cursor: 'pointer' }
      : styles.spoiler;
  const coverStyle: CSSProperties = hasParticles
    ? { ...baseCoverStyle, ...PARTICLES_HOST_STYLE }
    : baseCoverStyle;

  return (
    <span
      className={ENRM_SPOILER_CLASS}
      style={coverStyle}
      data-revealed={isRevealed ? '' : undefined}
      role={isActive ? 'button' : undefined}
      tabIndex={isActive ? 0 : isRevealed ? -1 : undefined}
      onClick={isActive ? handleClick : undefined}
      onKeyDown={isActive ? handleKeyDown : undefined}
      onContextMenu={isActive ? handleContextMenu : undefined}
    >
      <span
        className={ENRM_SPOILER_CONTENT_CLASS}
        style={isRevealed || isImageOnly ? undefined : CONCEALED_CONTENT_STYLE}
      >
        <ConcealedSpoilerContext.Provider
          value={isAncestorConcealed || !isRevealed}
        >
          <ImageOnlySpoilerContext.Provider value={isImageOnly}>
            <SpoilerParticlesContext.Provider value={particlesContext}>
              {renderChildren(node)}
            </SpoilerParticlesContext.Provider>
          </ImageOnlySpoilerContext.Provider>
        </ConcealedSpoilerContext.Provider>
      </span>
      {hasParticles && !isAncestorConcealed && (
        <SpoilerParticles
          concealed={!isRevealed}
          color={style.spoiler.color}
          density={style.spoiler.particles.density}
          speed={style.spoiler.particles.speed}
          onUnavailable={fallBackToSolid}
        />
      )}
    </span>
  );
}

function CodeRenderer({ node, styles, renderChildren }: RendererProps) {
  return (
    <code style={styles.code}>{node.content ?? renderChildren(node)}</code>
  );
}

/**
 * Like native, the icon keeps its slot while it loads and gives it up if the
 * source fails, and a source that failed is skipped for 30 seconds. A tint is a
 * CSS mask, which cannot report failure, so the source is probed with an Image.
 * The mask is fetched in CORS mode, so the probe is too: a source the mask
 * cannot load gives up its slot. Keyed by `iconUri`, so a new source starts over.
 */
function LinkPillIcon({
  iconUri,
  tintColor,
}: {
  iconUri: string;
  tintColor: string | undefined;
}) {
  const [failed, setFailed] = useState(() => iconRetryDelay(iconUri) > 0);
  const fail = useCallback(() => {
    markIconFailed(iconUri);
    setFailed(true);
  }, [iconUri]);

  // Like native, a failed source is asked for again after 30 seconds, also
  // while this pill stays mounted.
  useEffect(() => {
    if (!failed) return undefined;
    const timer = setTimeout(() => setFailed(false), iconRetryDelay(iconUri));
    return () => clearTimeout(timer);
  }, [iconUri, failed]);

  useEffect(() => {
    if (!tintColor || failed) return undefined;
    let active = true;
    const probe = new Image();
    probe.crossOrigin = 'anonymous';
    probe.onerror = () => {
      if (!active) return;
      fail();
    };
    probe.src = iconUri;
    return () => {
      active = false;
    };
  }, [iconUri, tintColor, failed, fail]);

  if (failed) return null;
  if (tintColor) {
    return <span aria-hidden style={linkPillIconStyle(iconUri, tintColor)} />;
  }
  return (
    <img
      alt=""
      src={iconUri}
      style={linkPillIconStyle(iconUri, undefined)}
      onError={fail}
    />
  );
}

const URL_SCHEME = /^([a-z][a-z0-9+.-]*):/i;
const BROWSER_SCHEMES = new Set(['http', 'https', 'mailto', 'tel', 'sms']);

// Relative URLs and the schemes above are links the browser can open itself.
function isBrowserOpenable(url: string): boolean {
  const scheme = URL_SCHEME.exec(url.trim())?.[1];
  return !scheme || BROWSER_SCHEMES.has(scheme.toLowerCase());
}

function LinkRenderer({
  node,
  style,
  callbacks,
  capabilities,
  renderChildren,
}: RendererProps) {
  const url = node.attributes?.url;
  const isConcealed = useContext(ConcealedSpoilerContext);

  if (!url) return <>{renderChildren(node)}</>;

  if (isConcealed) {
    return (
      <span style={linkStyleForUrl(style, url)}>
        <InsideLinkContext.Provider value={true}>
          {renderChildren(node)}
        </InsideLinkContext.Provider>
      </span>
    );
  }

  const handleClick = (event: MouseEvent) => {
    // As in web routers, a modified click (new tab, new window) stays with the browser.
    const isModified =
      event.metaKey || event.ctrlKey || event.shiftKey || event.altKey;
    if (isModified && isBrowserOpenable(url)) return;

    if (callbacks.onLinkPress) {
      event.preventDefault();
      callbacks.onLinkPress({ url });
    }
  };

  const isLabelAllSpoilers = !hasContentOutsideSpoilers(node);
  const handleKeyDown = (event: KeyboardEvent<HTMLAnchorElement>) => {
    if (event.key !== 'Enter' || !isLabelAllSpoilers) return;
    if (event.target !== event.currentTarget) return;
    const link = event.currentTarget;
    if (link.querySelector(`.${ENRM_SPOILER_CLASS}[data-revealed]`)) return;
    const concealed = link.querySelectorAll<HTMLElement>(
      `.${ENRM_SPOILER_CLASS}`
    );
    if (concealed.length === 0) return;
    event.preventDefault();
    concealed.forEach((spoiler) =>
      spoiler.dispatchEvent(
        new window.KeyboardEvent('keydown', { key: 'Enter', bubbles: true })
      )
    );
  };

  const handleContextMenu = (event: MouseEvent) => {
    if (callbacks.onLinkLongPress) {
      event.preventDefault();
      callbacks.onLinkLongPress({ url });
    }
  };

  const rel = resolveLinkRel(url, capabilities.linkRel);

  const variant = linkPillFor(style, node);
  if (variant) {
    const { pill } = variant;
    const content = capabilities.linkPillContent?.[url];
    const originalText = extractNodeText(node);
    const label = content?.label || pill.label || undefined;
    const iconUri = content?.iconUri || pill.iconUri;
    // A per-link icon keeps its colors unless its own entry tints it.
    const iconTintColor =
      content?.iconTintColor ||
      (content?.iconUri ? undefined : pill.iconTintColor);
    const accessibleName =
      label && label !== originalText ? `${label}, ${originalText}` : undefined;

    return (
      <a
        href={url}
        style={{
          ...linkStyleForVariant(variant),
          ...linkPillStyle(pill),
        }}
        target="_blank"
        rel={rel}
        aria-label={accessibleName}
        onClick={handleClick}
        onContextMenu={handleContextMenu}
      >
        {iconUri ? (
          <LinkPillIcon
            key={iconUri}
            iconUri={iconUri}
            tintColor={iconTintColor || undefined}
          />
        ) : null}
        <span style={linkPillLabelStyle}>{label ?? originalText}</span>
      </a>
    );
  }

  return (
    <a
      href={url}
      style={linkStyleForUrl(style, url)}
      target="_blank"
      rel={rel}
      onClick={handleClick}
      onKeyDown={handleKeyDown}
      onContextMenu={handleContextMenu}
    >
      <InsideLinkContext.Provider value={true}>
        {renderChildren(node)}
      </InsideLinkContext.Provider>
    </a>
  );
}

function resolveLinkRel(
  url: string,
  linkRel?: string | ((url: string) => string | undefined)
): string {
  const extra = typeof linkRel === 'function' ? linkRel(url) : linkRel;
  if (!extra) return 'noopener noreferrer';
  const tokens = ['noopener', 'noreferrer'];
  const seen = new Set(tokens);
  for (const token of extra.trim().split(/\s+/)) {
    if (!token) continue;
    const lower = token.toLowerCase();
    if (!seen.has(lower)) {
      seen.add(lower);
      tokens.push(token);
    }
  }
  return tokens.join(' ');
}

function hasContentOutsideSpoilers(node: ASTNode): boolean {
  if (node.type === 'Spoiler') return false;
  if (node.type === 'SoftBreak' || node.type === 'LineBreak') return false;
  if (!node.children?.length) {
    return node.type !== 'Text' || (node.content ?? '').trim() !== '';
  }
  return node.children.some(hasContentOutsideSpoilers);
}

function LatexMathInlineRenderer({
  node,
  styles,
  callbacks,
  capabilities,
}: RendererProps) {
  const content = extractNodeText(node);

  return (
    <KaTeXRenderer
      content={content}
      katex={capabilities.katex}
      displayMode={false}
      style={styles.mathInline}
      onError={callbacks.onLatexError}
    />
  );
}

export const inlineRenderers: RendererMap = {
  Text: TextRenderer,
  LineBreak: LineBreakRenderer,
  SoftBreak: SoftBreakRenderer,
  Strong: StrongRenderer,
  Emphasis: EmphasisRenderer,
  Strikethrough: StrikethroughRenderer,
  Underline: UnderlineRenderer,
  Superscript: SuperscriptRenderer,
  Subscript: SubscriptRenderer,
  Highlight: HighlightRenderer,
  Spoiler: SpoilerRenderer,
  Code: CodeRenderer,
  Link: LinkRenderer,
  LatexMathInline: LatexMathInlineRenderer,
};
