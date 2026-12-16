import {
  memo,
  useState,
  useEffect,
  useLayoutEffect,
  useMemo,
  useReducer,
  useRef,
  useSyncExternalStore,
  type CSSProperties,
  type ReactNode,
} from 'react';
import type { EnrichedMarkdownTextProps } from '../types/MarkdownTextProps.web';
import {
  useMarkdownStreamEnded,
  useMarkdownStreamSnapshot,
} from '../markdownStream';
import { normalizeMarkdownStyle } from '../normalizeMarkdownStyle.web';
import { useAdmonitionTitles } from '../admonitionDefaults';
import {
  zeroTrailingMargins,
  parseErrorFallbackStyle,
  buildStyles,
} from './styles';
import {
  isParserReady,
  loadParser,
  parseMarkdownSync,
  parseStreamingMarkdownSync,
  type StreamingParseResult,
  subscribeParserReady,
} from './parseMarkdown';
import { recognizeTextLinks } from './recognizeTextLinks';
import { RenderNode, type RenderNodeProps } from './renderers';
import type { ASTNode, RendererCallbacks, RenderCapabilities } from './types';
import { indexTaskItems, markInlineImages } from './utils';
import { collectBlocks, type CollectedBlocks } from './blockSlots';
import { StreamingAnimator } from './streamingAnimator';
import { usePacedMarkdown } from './streamingPacer';
import { useResolvedImageSources } from '../imageSources';
import { useLinksChange } from '../linkOccurrences';
import { hasRenderers, useRenderedBlocks } from '../blockRenderers';
import { useStreamingEffectOptions } from '../streamingEffectOptions';
import type { MarkdownImageOccurrence } from '../types/markdownBlocks';
import type { LatexErrorEvent } from '../types/events';
import { loadKaTeX, subscribeKaTeX } from './katex';
import { ENRM_TEXT_CLASS, ENRM_SELECTION_BG_VAR } from './globalStyles';
import { filterNativeOnlyProps } from './nativeProps';
import { isDev } from '../utils/isDev';
import { trailingCodeBlock } from './codeHighlight';
import { useCodeBlockWrap } from './codeBlockWrap';

const EMPTY: CollectedBlocks = { blocks: [], images: [], links: [] };

// `ast` is null when the parse threw; `error` is what it threw.
interface ParseResult {
  ast: ASTNode | null;
  collected: CollectedBlocks;
  openCodeBlock?: ASTNode;
  showsOnlyFinishedBlocks: boolean;
  error: unknown;
}

const TopLevelNode = memo(function TopLevelNode(
  props: RenderNodeProps & { animationKey: number }
) {
  return <RenderNode {...props} />;
});

interface ShownBlocks {
  shown: ASTNode[];
  taskItemsAfter: number[];
}

interface StreamedDocument {
  reuseKey: string;
  result: StreamingParseResult;
  blocks: ShownBlocks;
}

function showBlocks(
  result: StreamingParseResult,
  previous: ShownBlocks | undefined,
  textLinkRegex: RegExp | undefined,
  inlineCodeLinkRegex: RegExp | undefined
): ShownBlocks {
  const reused = previous ? result.sharedBlocks : 0;
  const shown = previous?.shown.slice(0, reused) ?? [];
  const taskItemsAfter = previous?.taskItemsAfter.slice(0, reused) ?? [];
  const counter = { value: taskItemsAfter[reused - 1] ?? 0 };
  for (const block of (result.ast.children ?? []).slice(reused)) {
    indexTaskItems(block, counter);
    taskItemsAfter.push(counter.value);
    markInlineImages(block);
    shown.push(recognizeTextLinks(block, textLinkRegex, inlineCodeLinkRegex));
  }
  return { shown, taskItemsAfter };
}

let warnedStreamingParseFailed = false;

function warnStreamingParseFailed(error: unknown) {
  if (isDev && !warnedStreamingParseFailed) {
    warnedStreamingParseFailed = true;
    console.warn(
      '[EnrichedMarkdownText] Streaming parse failed, rendering without streaming:',
      error
    );
  }
}

// The server never loads the WASM, so hydration starts from "not ready" too.
const isParserReadyOnServer = () => false;

export const EnrichedMarkdownText = ({
  markdown: markdownProp = '',
  stream,
  streaming: streamingProp,
  streamingConfig,
  markdownStyle = {},
  admonitionTitles,
  md4cFlags = {},
  linkRecognition,
  linkPillContent,
  onLinkPress,
  onLinkLongPress,
  onImagePress,
  onTaskListItemPress,
  onCodeBlockPress,
  onLatexError,
  onCopyPress,
  onStreamingEnd,
  renderers,
  resolveImageSource,
  onLinksChange,
  enableTaskListItemToggle = true,
  enableCodeBlockWrapToggle = true,
  accessibilityLabels,
  allowTrailingMargin = false,
  containerStyle,
  selectable = true,
  dir,
  selectionColor,
  spoilerOverlay = 'particles',
  testID,
  className,
  ...rest
}: EnrichedMarkdownTextProps) => {
  const streamSnapshot = useMarkdownStreamSnapshot(stream);
  const streamEnded = useMarkdownStreamEnded(stream);
  const tableMode = streamingConfig?.tableMode ?? 'progressive';
  const codeBlockMode = streamingConfig?.codeBlockMode ?? 'progressive';
  const mediaMode = streamingConfig?.mediaMode ?? 'progressive';
  const animation = useStreamingEffectOptions(streamingConfig?.animation);
  const markdownStyleKey = JSON.stringify(markdownStyle);
  const normalizedStyle = useMemo(
    () => normalizeMarkdownStyle(JSON.parse(markdownStyleKey)),
    [markdownStyleKey]
  );
  const linkPillContentKey = linkPillContent
    ? JSON.stringify(linkPillContent)
    : '';
  const stableLinkPillContent = useMemo<
    EnrichedMarkdownTextProps['linkPillContent']
  >(
    () => (linkPillContentKey ? JSON.parse(linkPillContentKey) : undefined),
    [linkPillContentKey]
  );
  const resolvedAdmonitionTitles = useAdmonitionTitles(admonitionTitles);

  const renderersEnabled = hasRenderers(renderers);
  // Collecting hashes every image and link: only when something reads it.
  const collectEnabled =
    renderersEnabled || resolveImageSource != null || onLinksChange != null;
  const [loadFailed, setLoadFailed] = useState(false);

  const {
    underline = false,
    latexMath = true,
    superscript = false,
    subscript = false,
    highlight = false,
    hardSoftBreaks = false,
    preserveBlankLines = false,
    admonitions = true,
  } = md4cFlags;

  // A regex literal in JSX is a new object every render; re-parse only when its text changes.
  const textLinkRegex = linkRecognition?.text;
  const inlineCodeLinkRegex = linkRecognition?.inlineCode;
  const textLinkKey = textLinkRegex?.toString() ?? null;
  const inlineCodeLinkKey = inlineCodeLinkRegex?.toString() ?? null;

  const parserReady = useSyncExternalStore(
    subscribeParserReady,
    isParserReady,
    isParserReadyOnServer
  );
  const source = {
    markdown: streamSnapshot?.text ?? markdownProp,
    streaming: streamingProp ?? (streamEnded != null && !streamEnded),
  };
  const { markdown, streaming } = usePacedMarkdown(
    source,
    streamingConfig?.smooth ?? false,
    parserReady
  );

  // Only the first load waits; once the WASM is up, every render parses the
  // markdown it was given, so no commit shows empty or previous content.
  useEffect(() => {
    if (parserReady) return;
    let cancelled = false;
    // A load that succeeds flips `parserReady`, which supersedes `loadFailed`.
    loadParser().catch((error) => {
      if (cancelled) return;
      if (isDev) {
        console.error('[EnrichedMarkdownText] Parser failed to load:', error);
      }
      setLoadFailed(true);
    });
    return () => {
      cancelled = true;
    };
    // A new markdown retries a load that failed, as each parse used to.
  }, [parserReady, markdown]);

  const streamed = useRef<StreamedDocument | null>(null);
  const parsed = useMemo<ParseResult | null>(() => {
    if (!parserReady) return null;
    try {
      const flags = {
        underline,
        latexMath,
        superscript,
        subscript,
        highlight,
        hardSoftBreaks,
        preserveBlankLines,
        admonitions,
      };
      const reuseKey = JSON.stringify([
        flags,
        tableMode,
        codeBlockMode,
        mediaMode,
        textLinkKey,
        inlineCodeLinkKey,
      ]);
      const previous =
        streamed.current?.reuseKey === reuseKey ? streamed.current : null;
      const parsePlain = (): StreamingParseResult => ({
        ast: parseMarkdownSync(markdown, flags),
        endsInsideOpenCodeFence: false,
        showsOnlyFinishedBlocks: false,
        document: 0,
        sharedBlocks: 0,
      });
      const parseStreaming = () => {
        try {
          return parseStreamingMarkdownSync(
            markdown,
            flags,
            { tableMode, codeBlockMode, mediaMode },
            previous?.result
          );
        } catch (error) {
          warnStreamingParseFailed(error);
          return parsePlain();
        }
      };
      const result = streaming ? parseStreaming() : parsePlain();
      const blocks = showBlocks(
        result,
        previous?.blocks,
        textLinkRegex,
        inlineCodeLinkRegex
      );
      streamed.current = { reuseKey, result, blocks };
      const ast =
        blocks.shown.length > 0
          ? { ...result.ast, children: blocks.shown }
          : result.ast;
      return {
        collected: collectEnabled
          ? collectBlocks(result.ast, result.endsInsideOpenCodeFence)
          : EMPTY,
        ast,
        openCodeBlock: result.endsInsideOpenCodeFence
          ? trailingCodeBlock(ast)
          : undefined,
        showsOnlyFinishedBlocks: result.showsOnlyFinishedBlocks,
        error: null,
      };
    } catch (error) {
      return {
        ast: null,
        collected: EMPTY,
        showsOnlyFinishedBlocks: false,
        error,
      };
    }
    // The regexes are keyed by their text, see above.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [
    parserReady,
    markdown,
    streaming,
    tableMode,
    codeBlockMode,
    mediaMode,
    underline,
    latexMath,
    superscript,
    subscript,
    highlight,
    hardSoftBreaks,
    preserveBlankLines,
    admonitions,
    textLinkKey,
    inlineCodeLinkKey,
    collectEnabled,
  ]);

  useEffect(() => {
    if (parsed && !parsed.ast && isDev) {
      console.error('[EnrichedMarkdownText] Parse failed:', parsed.error);
    }
  }, [parsed]);

  useStreamingEnd(
    source.streaming,
    streaming || (parsed === null && !loadFailed),
    onStreamingEnd
  );

  const ast = parsed?.ast ?? null;
  const collected = parsed?.collected ?? EMPTY;

  const [, renderSettledText] = useReducer((count: number) => count + 1, 0);
  const [animator] = useState(() => new StreamingAnimator(renderSettledText));
  useEffect(() => animator.mount(), [animator]);
  if (parsed?.ast) {
    animator.update(parsed.ast, {
      streaming,
      showsOnlyFinishedBlocks: parsed.showsOnlyFinishedBlocks,
      animation,
    });
  }

  // Subscribed, so a `registerKaTeX` call after mount re-renders with math.
  const katex = useSyncExternalStore(
    subscribeKaTeX,
    () => (latexMath ? loadKaTeX() : null),
    () => null
  );

  // Each failing expression is reported once per instance, and
  // the record outlives `markdown` changes so a stream does not repeat it.
  const reportedLatexErrors = useRef(new Set<string>());
  const reportLatexError = useMemo(() => {
    if (!onLatexError) return undefined;
    return (event: LatexErrorEvent) => {
      const key = `${event.displayMode ? '$$' : '$'}${event.source}`;
      if (reportedLatexErrors.current.has(key)) return;
      reportedLatexErrors.current.add(key);
      onLatexError(event);
    };
  }, [onLatexError]);

  const handlers = useRef<RendererCallbacks>({});
  useLayoutEffect(() => {
    handlers.current = {
      onLinkPress,
      onLinkLongPress,
      onImagePress,
      onTaskListItemPress,
      onCodeBlockPress,
      onLatexError: reportLatexError,
      onCopyPress,
    };
  });
  const hasLinkPress = onLinkPress != null;
  const hasLinkLongPress = onLinkLongPress != null;
  const hasImagePress = onImagePress != null;
  const hasTaskListItemPress = onTaskListItemPress != null;
  const hasCodeBlockPress = onCodeBlockPress != null;
  const hasLatexError = reportLatexError != null;
  const hasCopyPress = onCopyPress != null;
  const callbacks = useMemo<RendererCallbacks>(
    () => ({
      onLinkPress: latest(handlers, hasLinkPress, (c) => c.onLinkPress),
      onLinkLongPress: latest(
        handlers,
        hasLinkLongPress,
        (c) => c.onLinkLongPress
      ),
      onImagePress: latest(handlers, hasImagePress, (c) => c.onImagePress),
      onTaskListItemPress: latest(
        handlers,
        hasTaskListItemPress,
        (c) => c.onTaskListItemPress
      ),
      onCodeBlockPress: latest(
        handlers,
        hasCodeBlockPress,
        (c) => c.onCodeBlockPress
      ),
      onLatexError: latest(handlers, hasLatexError, (c) => c.onLatexError),
      onCopyPress: latest(handlers, hasCopyPress, (c) => c.onCopyPress),
    }),
    [
      hasLinkPress,
      hasLinkLongPress,
      hasImagePress,
      hasTaskListItemPress,
      hasCodeBlockPress,
      hasLatexError,
      hasCopyPress,
    ]
  );

  const renderedBlocks = useRenderedBlocks(collected.blocks, renderers);
  const blockSlots = useSameEntries(
    useMemo(() => {
      if (!renderersEnabled) return undefined;
      const slots = new Map<string, ReactNode>();
      for (const { block, element } of renderedBlocks) {
        slots.set(block.id, element);
      }
      return slots;
    }, [renderersEnabled, renderedBlocks])
  );

  const imageSources = useSameEntries(
    useImageSources(collected.images, resolveImageSource)
  );
  // Nothing is known before the first parse.
  useLinksChange(collected.links, onLinksChange, collected !== EMPTY);

  const openCodeBlock = parsed?.openCodeBlock;

  const codeBlockWrap = useCodeBlockWrap(
    ast,
    markdown,
    enableCodeBlockWrapToggle,
    accessibilityLabels
  );

  const blockDir = dir === 'ltr' || dir === 'rtl' ? undefined : 'auto';
  const capabilities = useMemo<RenderCapabilities>(
    () => ({
      katex,
      enableTaskListItemToggle,
      blockSlots,
      imageSources,
      blockDir,
      linkPillContent: stableLinkPillContent,
      admonitionTitles: resolvedAdmonitionTitles,
      spoilerOverlay,
      codeBlockWrap,
      animator,
    }),
    [
      katex,
      enableTaskListItemToggle,
      blockSlots,
      imageSources,
      blockDir,
      stableLinkPillContent,
      resolvedAdmonitionTitles,
      spoilerOverlay,
      codeBlockWrap,
      animator,
    ]
  );

  const lastCapabilities = useMemo(
    () => (openCodeBlock ? { ...capabilities, openCodeBlock } : capabilities),
    [capabilities, openCodeBlock]
  );

  const lastChildStyle = useMemo(
    () =>
      allowTrailingMargin
        ? normalizedStyle
        : zeroTrailingMargins(normalizedStyle),
    [normalizedStyle, allowTrailingMargin]
  );

  const styles = useMemo(() => buildStyles(normalizedStyle), [normalizedStyle]);

  const lastChildStyles = useMemo(
    () => buildStyles(lastChildStyle),
    [lastChildStyle]
  );

  const wrapperStyle = useMemo<CSSProperties>(
    () => ({
      display: 'flex',
      flexDirection: 'column',
      // Break a word longer than the line (usually a URL) instead of letting
      // it overflow, as native does.
      overflowWrap: 'break-word',
      ...(containerStyle as CSSProperties),
      ...(selectable ? undefined : { userSelect: 'none' }),
      ...(selectionColor
        ? ({ [ENRM_SELECTION_BG_VAR]: selectionColor } as CSSProperties)
        : null),
    }),
    [containerStyle, selectable, selectionColor]
  );

  const domProps = filterNativeOnlyProps(rest);
  const rootClassName = className
    ? `${ENRM_TEXT_CLASS} ${className}`
    : ENRM_TEXT_CLASS;

  if (parsed ? !parsed.ast : loadFailed) {
    return (
      <div
        className={rootClassName}
        style={wrapperStyle}
        dir={dir}
        data-testid={testID}
        {...domProps}
      >
        <pre style={parseErrorFallbackStyle}>{markdown}</pre>
      </div>
    );
  }

  if (!ast) return null;

  const children = ast.children ?? [];
  const lastIdx = children.length - 1;

  return (
    <div
      className={rootClassName}
      style={wrapperStyle}
      dir={dir}
      data-testid={testID}
      {...domProps}
    >
      {children.map((child, index) => (
        <TopLevelNode
          key={child.attributes?.blockSlotId ?? `${child.type}-${index}`}
          node={child}
          style={index === lastIdx ? lastChildStyle : normalizedStyle}
          styles={index === lastIdx ? lastChildStyles : styles}
          callbacks={callbacks}
          capabilities={index === lastIdx ? lastCapabilities : capabilities}
          animationKey={animator.animationKey(index)}
        />
      ))}
    </div>
  );
};

function useStreamingEnd(
  isRequested: boolean,
  isUnfinished: boolean,
  onStreamingEnd: (() => void) | undefined
): void {
  const last = useRef({
    isRequested: false,
    hasStreamed: false,
    onStreamingEnd,
  });
  useEffect(() => {
    const previous = last.current;
    const restarts = isRequested && !previous.isRequested;
    const ends =
      previous.hasStreamed && (restarts || !(isRequested || isUnfinished));
    last.current = {
      isRequested,
      hasStreamed: isRequested || (previous.hasStreamed && !ends),
      onStreamingEnd,
    };
    if (ends) (restarts ? previous : last.current).onStreamingEnd?.();
  }, [isRequested, isUnfinished, onStreamingEnd]);
}

function latest<E>(
  handlers: { current: RendererCallbacks },
  present: boolean,
  read: (callbacks: RendererCallbacks) => ((event: E) => void) | undefined
): ((event: E) => void) | undefined {
  return present ? (event) => read(handlers.current)?.(event) : undefined;
}

function useSameEntries<V>(
  map: ReadonlyMap<string, V> | undefined
): ReadonlyMap<string, V> | undefined {
  const kept = useRef(map);
  return useMemo(() => {
    if (!sameEntries(map, kept.current)) kept.current = map;
    return kept.current;
  }, [map]);
}

function sameEntries<V>(
  a: ReadonlyMap<string, V> | undefined,
  b: ReadonlyMap<string, V> | undefined
): boolean {
  if (!a || !b || a.size !== b.size) return a === b;
  for (const [key, value] of a) {
    if (!b.has(key) || b.get(key) !== value) return false;
  }
  return true;
}

/**
 * The `imageSources` capability: resolved `src` by occurrence id, `null` while
 * pending or without a usable uri, no entry for images that keep the Markdown
 * URL. Headers cannot be honored by `<img>` and are dropped. See
 * `useResolvedImageSources` for the resolution rules.
 */
function useImageSources(
  images: MarkdownImageOccurrence[],
  resolve: EnrichedMarkdownTextProps['resolveImageSource']
): ReadonlyMap<string, string | null> | undefined {
  const resolved = useResolvedImageSources(images, resolve, resolve != null);
  return useMemo(() => {
    if (!resolved) return undefined;
    const result = new Map<string, string | null>();
    for (const [id, resolution] of resolved) {
      if (resolution.state === 'markdown') continue;
      result.set(
        id,
        resolution.state === 'resolved' ? resolution.source.uri || null : null
      );
    }
    return result;
  }, [resolved]);
}

export default EnrichedMarkdownText;
