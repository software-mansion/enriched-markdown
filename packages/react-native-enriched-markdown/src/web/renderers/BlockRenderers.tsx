import { useContext, useEffect, useMemo, useRef, useState } from 'react';
import type { CSSProperties, KeyboardEvent, ReactNode } from 'react';
import { extractNodeText, filenameFromUrl } from '../utils';
import {
  SYNTAX_TOKEN_KEYS,
  useHighlightTokens,
  type HighlightTokens,
} from '../codeHighlight';
import { displayLanguageName } from '../parseMarkdown';
import { CodeBlockHeaderButton } from './CodeBlockHeaderButton';
import {
  COPIED_ICON_PATH,
  COPY_ICON_PATH,
  WRAP_ICON_PATH,
} from './codeBlockIcons';
import type { MarkdownStyleInternal } from '../../types/MarkdownStyle.web';
import type {
  ASTNode,
  RenderCapabilities,
  RendererProps,
  RendererMap,
} from '../types';
import { lineHeightOutside, toHeadingLevel } from '../styles';
import { withPillLineHeight } from '../linkPills';
import { KaTeXRenderer } from './KaTeXRenderer';
import { SpoilerParticles } from './SpoilerParticles';
import {
  ADMONITION_ICON_PATHS,
  ADMONITION_ICON_VIEWBOX,
} from './admonitionIcons';
import {
  DEFAULT_ADMONITION_TITLES,
  type AdmonitionType,
} from '../../admonitionDefaults';
import {
  ENRM_ADMONITION_CLASS,
  ENRM_SPOILER_IMAGE_CLASS,
  ENRM_SPOILER_IMAGE_COVER_CLASS,
} from '../globalStyles';
import {
  ConcealedSpoilerContext,
  ImageOnlySpoilerContext,
  SpoilerParticlesContext,
  InsideLinkContext,
} from './ConcealedSpoilerContext';

const LIST_ITEM_PARAGRAPH_STYLE: CSSProperties = { display: 'block' };

function ParagraphRenderer({
  node,
  style,
  styles,
  parentType,
  index,
  capabilities,
  renderChildren,
}: RendererProps) {
  const isImageOnly =
    node.children?.length === 1 && node.children[0]?.type === 'Image';
  const inQuote = parentType === 'Blockquote' || parentType === 'Admonition';

  const slot = blockSlotFor(node, capabilities);
  if (slot !== undefined) {
    const spacing = isImageOnly
      ? styles.image
      : inQuote
        ? styles.paragraphInBlockquote
        : styles.paragraph;
    return <div style={slotSpacing(spacing)}>{slot}</div>;
  }

  if (isImageOnly) return <>{renderChildren(node)}</>;

  if (inQuote) {
    return (
      <p
        style={withPillLineHeight(
          styles.paragraphInBlockquote,
          style,
          node,
          style.paragraph.lineHeight
        )}
      >
        {renderChildren(node)}
      </p>
    );
  }

  // The list item raises its own line height for pills.
  if (parentType === 'ListItem') {
    return (
      <span style={index ? LIST_ITEM_PARAGRAPH_STYLE : undefined}>
        {renderChildren(node)}
      </span>
    );
  }

  return (
    <p
      style={withPillLineHeight(
        styles.paragraph,
        style,
        node,
        style.paragraph.lineHeight
      )}
      dir={capabilities.blockDir}
    >
      {renderChildren(node)}
    </p>
  );
}

function HeadingRenderer({
  node,
  style,
  styles,
  capabilities,
  renderChildren,
}: RendererProps) {
  const Tag = toHeadingLevel(node.attributes?.level ?? '1');
  return (
    <Tag
      style={withPillLineHeight(
        styles[Tag],
        style,
        node,
        style[Tag].lineHeight
      )}
      dir={capabilities.blockDir}
    >
      {renderChildren(node)}
    </Tag>
  );
}

function BlockquoteRenderer({
  node,
  styles,
  capabilities,
  renderChildren,
}: RendererProps) {
  return (
    <blockquote style={styles.blockquote} dir={capabilities.blockDir}>
      {renderChildren(node)}
    </blockquote>
  );
}

// A long title must not squeeze the icon.
const ADMONITION_ICON_STYLE: CSSProperties = { flexShrink: 0 };

const ADMONITION_TITLE_STYLE: CSSProperties = {
  minWidth: 0,
  overflowX: 'clip',
  textOverflow: 'ellipsis',
  whiteSpace: 'nowrap',
};

function AdmonitionRenderer({
  node,
  style,
  styles,
  capabilities,
  renderChildren,
}: RendererProps) {
  const type = (node.attributes?.admonitionType ?? 'note') as AdmonitionType;
  const blockquote = style.blockquote;
  const colors = blockquote.admonitions[type] ?? blockquote.admonitions.note;
  const title =
    capabilities.admonitionTitles?.[type] ?? DEFAULT_ADMONITION_TITLES[type];
  const tint = colors.color;
  const iconSize = Math.ceil(blockquote.fontSize);
  // Reuse the blockquote box geometry; override the accent bar + fill per type.
  const boxStyle: CSSProperties = {
    ...styles.blockquote,
    borderInlineStart: `${blockquote.borderWidth}px solid ${tint}`,
    backgroundColor: colors.backgroundColor,
  };
  const headerStyle: CSSProperties = {
    display: 'flex',
    alignItems: 'center',
    gap: Math.round(iconSize * 0.4),
    marginBottom: Math.round(blockquote.fontSize * 0.4),
    color: tint,
    fontWeight: 'bold',
    fontSize: blockquote.fontSize,
    lineHeight: 1.2,
  };
  return (
    <div
      className={ENRM_ADMONITION_CLASS}
      style={boxStyle}
      dir={capabilities.blockDir}
    >
      <div style={headerStyle}>
        <svg
          width={iconSize}
          height={iconSize}
          viewBox={`0 0 ${ADMONITION_ICON_VIEWBOX} ${ADMONITION_ICON_VIEWBOX}`}
          fill={tint}
          style={ADMONITION_ICON_STYLE}
          aria-hidden="true"
        >
          <path d={ADMONITION_ICON_PATHS[type]} />
        </svg>
        {/* <bdi>: own direction, skipped by the box's dir="auto". */}
        {title ? <bdi style={ADMONITION_TITLE_STYLE}>{title}</bdi> : null}
      </div>
      {renderChildren(node)}
    </div>
  );
}

function renderHighlighted(
  text: string,
  tokens: HighlightTokens,
  codeBlock: MarkdownStyleInternal['codeBlock']
): ReactNode[] {
  const parts: ReactNode[] = [];
  let at = 0;
  for (let i = 0; i < tokens.length; i += 3) {
    const color = codeBlock.syntaxColors[SYNTAX_TOKEN_KEYS[tokens[i + 2]!]!];
    if (!color || color === codeBlock.color) continue;
    const start = tokens[i]!;
    const end = tokens[i + 1]!;
    if (start > at) parts.push(text.slice(at, start));
    parts.push(
      <span key={i} style={{ color }}>
        {text.slice(start, end)}
      </span>
    );
    at = end;
  }
  parts.push(text.slice(at));
  return parts;
}

function trimTrailingNewlines(text: string): string {
  let end = text.length;
  while (end > 0 && text.charCodeAt(end - 1) === 10) end--;
  return text.slice(0, end);
}

const COPY_LABEL = 'Copy';

const COPY_FEEDBACK_MS = 1500;

function useCopyFeedback(code: string, language: string, pending: boolean) {
  const [copied, setCopied] = useState<{
    code: string;
    language: string;
  } | null>(null);
  const fadeInRef = useRef<() => void>(null);
  const showsCheckmark =
    !pending && copied?.code === code && copied.language === language;

  useEffect(() => {
    if (!copied) return;
    if (!showsCheckmark) {
      setCopied(null);
      return;
    }
    const timer = setTimeout(() => {
      setCopied(null);
      fadeInRef.current?.();
    }, COPY_FEEDBACK_MS);
    return () => clearTimeout(timer);
  }, [copied, showsCheckmark]);

  return {
    fadeInRef,
    showsCheckmark,
    showCheckmark: () => setCopied({ code, language }),
  };
}

function CodeBlockRenderer({
  node,
  style,
  styles,
  renderChildren,
  callbacks,
  capabilities,
}: RendererProps) {
  const slot = blockSlotFor(node, capabilities);
  const language = node.attributes?.language;
  const text = extractNodeText(node);
  const code = trimTrailingNewlines(text);
  const pending = capabilities.openCodeBlock === node;
  const tokens = useHighlightTokens(
    code,
    language,
    slot === undefined,
    pending
  );
  const highlighted = useMemo(
    () => (tokens ? renderHighlighted(text, tokens, style.codeBlock) : null),
    [text, tokens, style.codeBlock]
  );
  const languageName = useMemo(
    () => displayLanguageName(language ?? ''),
    [language]
  );
  const { fadeInRef, showsCheckmark, showCheckmark } = useCopyFeedback(
    code,
    language ?? '',
    pending
  );

  if (slot !== undefined) {
    return <div style={slotSpacing(styles.codeBlock)}>{slot}</div>;
  }

  const label = language ? `Code block: ${language}` : 'Code block';
  const content = highlighted ?? renderChildren(node);

  const copy = () => {
    if (!code) return;
    navigator.clipboard?.writeText(code).then(showCheckmark, () => {});
    callbacks.onCopyPress?.({ code, language: language ?? '' });
  };

  const wrap = capabilities.codeBlockWrap;
  const wrapped = wrap?.wrapped.has(node) ?? false;
  const preStyle = wrapped ? styles.codeBlockPreWrapped : styles.codeBlockPre;

  const press = () =>
    callbacks.onCodeBlockPress?.({ code, language: language ?? '' });

  // Don't fire while code text is selected - selection stays separate from the tap.
  const handleClick = () => {
    const selection =
      typeof window !== 'undefined' ? window.getSelection() : null;
    if (selection && !selection.isCollapsed) return;
    press();
  };

  const handleKeyDown = (event: KeyboardEvent<HTMLPreElement>) => {
    if (event.repeat) return;
    if (event.key === 'Enter' || event.key === ' ') {
      event.preventDefault();
      press();
    }
  };

  const pressProps = callbacks.onCodeBlockPress && {
    role: 'button',
    tabIndex: 0,
    onClick: handleClick,
    onKeyDown: handleKeyDown,
    style: { ...preStyle, cursor: 'pointer' },
  };

  return (
    <div style={styles.codeBlock} dir="ltr">
      <div style={styles.codeBlockHeader}>
        {languageName ? (
          <span style={styles.codeBlockLanguage} aria-hidden="true">
            {languageName}
          </span>
        ) : null}
        <div style={styles.codeBlockHeaderButtons}>
          {wrap ? (
            <CodeBlockHeaderButton
              styles={styles}
              label={wrapped ? wrap.labels.unwrap : wrap.labels.wrap}
              icon={WRAP_ICON_PATH}
              roundCaps
              active={wrapped}
              onPress={() => wrap.toggle(node)}
            />
          ) : null}
          <CodeBlockHeaderButton
            styles={styles}
            label={COPY_LABEL}
            icon={showsCheckmark ? COPIED_ICON_PATH : COPY_ICON_PATH}
            roundCaps={showsCheckmark}
            disabled={pending}
            fadeInRef={fadeInRef}
            onPress={copy}
          />
        </div>
      </div>
      <div style={styles.codeBlockDivider} />
      <pre style={preStyle} aria-label={label} {...pressProps}>
        <code style={styles.codeBlockFont}>{content}</code>
      </pre>
    </div>
  );
}

function ThematicBreakRenderer({ styles }: RendererProps) {
  return <hr style={styles.thematicBreak} />;
}

// Each blank line in the source becomes one empty line. Rendered as a spacer
// sized to the paragraph line height (rather than a run of <br>, whose height
// would follow the container line height) so the vertical rhythm matches the
// surrounding paragraphs. Any extra block spacing is left to the caller.
function BlankLineRenderer({ node, style }: RendererProps) {
  const count = Number.parseInt(node.attributes?.count ?? '0', 10);
  const lines = Number.isFinite(count) ? Math.max(0, count) : 0;
  if (lines === 0) return null;
  const lineHeight = lineHeightOutside(style.paragraph);
  return (
    <div
      aria-hidden="true"
      style={{
        height:
          typeof lineHeight === 'string'
            ? `calc(${lines} * (${lineHeight}))`
            : lines * lineHeight,
      }}
    />
  );
}

// A replacement keeps the vertical spacing of the block it stands in for, as the
// native hosts give its placeholder the block's margins.
function slotSpacing(style: CSSProperties): CSSProperties {
  return { marginTop: style.marginTop, marginBottom: style.marginBottom };
}

// A block slot the app filled, or undefined to keep the default rendering.
function blockSlotFor(
  node: ASTNode,
  capabilities: RenderCapabilities
): ReactNode | undefined {
  const id = node.attributes?.blockSlotId;
  if (id === undefined) return undefined;
  return capabilities.blockSlots?.get(id);
}

function ImageRenderer({
  node,
  style,
  styles,
  callbacks,
  capabilities,
}: RendererProps) {
  const isConcealed = useContext(ConcealedSpoilerContext);
  const isInsideLink = useContext(InsideLinkContext);
  const isInImageOnlySpoiler = useContext(ImageOnlySpoilerContext);
  const spoilerParticles = useContext(SpoilerParticlesContext);
  const particles = spoilerParticles
    ? { spoiler: style.spoiler, ...spoilerParticles }
    : null;
  const url = node.attributes?.url;
  if (!url) return null;

  const occurrenceId = node.attributes?.imageOccurrenceId;
  const resolved =
    occurrenceId !== undefined && capabilities.imageSources?.has(occurrenceId)
      ? capabilities.imageSources.get(occurrenceId)
      : url;
  // A pending or failed resolution keeps the element, so layout holds, without a request.
  const src = resolved === null || resolved === '' ? undefined : resolved;

  const title = node.attributes?.title;
  const markdownAlt = extractNodeText(node).trim();
  const alt = markdownAlt || title || filenameFromUrl(url) || 'Image';
  const isInline = node.attributes?.isInline === true;
  const baseStyle = isInline ? styles.inlineImage : styles.image;
  let imgStyle: CSSProperties = baseStyle;
  if (isInImageOnlySpoiler) {
    imgStyle = { ...imgStyle, opacity: isConcealed ? 0 : 1 };
    if (isInline) {
      imgStyle = { ...imgStyle, display: 'block', verticalAlign: undefined };
    }
  }

  const interactive =
    callbacks.onImagePress != null && !isConcealed && !isInsideLink;
  if (!interactive) {
    const img = (
      <img
        src={src}
        alt={alt}
        title={title}
        style={imgStyle}
        className={isInImageOnlySpoiler ? ENRM_SPOILER_IMAGE_CLASS : undefined}
      />
    );
    return isInImageOnlySpoiler
      ? withSpoilerCover(
          img,
          baseStyle,
          isInline,
          isConcealed,
          styles,
          particles
        )
      : img;
  }

  const press = () => callbacks.onImagePress?.({ url, altText: markdownAlt });
  const handleKeyDown = (event: KeyboardEvent<HTMLImageElement>) => {
    if (event.repeat) return;
    if (event.key === 'Enter' || event.key === ' ') {
      event.preventDefault();
      press();
    }
  };

  const img = (
    <img
      src={src}
      alt={alt}
      title={title}
      style={imgStyle}
      className={isInImageOnlySpoiler ? ENRM_SPOILER_IMAGE_CLASS : undefined}
      role="button"
      tabIndex={0}
      aria-label={alt}
      onClick={press}
      onKeyDown={handleKeyDown}
    />
  );
  return isInImageOnlySpoiler
    ? withSpoilerCover(img, baseStyle, isInline, isConcealed, styles, particles)
    : img;
}

function withSpoilerCover(
  img: ReactNode,
  imgStyle: CSSProperties,
  isInline: boolean,
  isConcealed: boolean,
  styles: RendererProps['styles'],
  particles: {
    spoiler: RendererProps['style']['spoiler'];
    onUnavailable: () => void;
    covered: boolean;
  } | null
): ReactNode {
  const boxStyle: CSSProperties = isInline
    ? {
        position: 'relative',
        display: 'inline-block',
        verticalAlign: imgStyle.verticalAlign,
        lineHeight: 0,
      }
    : {
        position: 'relative',
        display: 'block',
        width: imgStyle.width === '100%' ? '100%' : 'fit-content',
        maxWidth: '100%',
      };
  const coverStyle: CSSProperties = particles
    ? SPOILER_COVER_STYLE
    : {
        ...SPOILER_COVER_STYLE,
        backgroundColor: styles.spoiler.backgroundColor,
        borderRadius: styles.spoiler.borderRadius,
        opacity: isConcealed ? 1 : 0,
      };
  return (
    <span style={boxStyle}>
      {img}
      <span
        className={ENRM_SPOILER_IMAGE_COVER_CLASS}
        style={coverStyle}
        aria-hidden
      >
        {particles && !particles.covered && (
          <SpoilerParticles
            concealed={isConcealed}
            color={particles.spoiler.color}
            density={particles.spoiler.particles.density}
            speed={particles.spoiler.particles.speed}
            onUnavailable={particles.onUnavailable}
          />
        )}
      </span>
    </span>
  );
}

const SPOILER_COVER_STYLE: CSSProperties = {
  position: 'absolute',
  inset: 0,
  pointerEvents: 'none',
};

function LatexMathDisplayRenderer({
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
      displayMode
      style={styles.mathDisplay}
      onError={callbacks.onLatexError}
    />
  );
}

function VideoRenderer({ node, styles, capabilities }: RendererProps) {
  const slot = blockSlotFor(node, capabilities);
  if (slot !== undefined) {
    return <div style={slotSpacing(styles.video)}>{slot}</div>;
  }

  const url = node.attributes?.url;
  if (!url) return null;

  const title = node.attributes?.title;
  const alt = extractNodeText(node).trim();
  const label = alt || title || 'Video';

  return (
    <video
      controls
      playsInline
      preload="metadata"
      style={styles.video}
      title={title}
      aria-label={label}
    >
      <source src={url} />
    </video>
  );
}

export const blockRenderers: RendererMap = {
  Paragraph: ParagraphRenderer,
  Heading: HeadingRenderer,
  Blockquote: BlockquoteRenderer,
  Admonition: AdmonitionRenderer,
  CodeBlock: CodeBlockRenderer,
  ThematicBreak: ThematicBreakRenderer,
  BlankLine: BlankLineRenderer,
  Image: ImageRenderer,
  LatexMathDisplay: LatexMathDisplayRenderer,
  Video: VideoRenderer,
};
