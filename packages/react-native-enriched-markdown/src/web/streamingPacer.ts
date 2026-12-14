import { useLayoutEffect, useState } from 'react';
import { publishInterval } from '../markdownStream';
import { StreamingPacerCore } from './streamingAnimationCore';

interface StreamedMarkdown {
  markdown: string;
  streaming: boolean;
}

class StreamingPacer {
  private core: StreamingPacerCore | null = null;
  private markdown = '';
  private isStreaming = false;
  private shown: StreamedMarkdown | null = null;
  private timer: ReturnType<typeof setTimeout> | undefined;

  constructor(
    private readonly onChange: (shown: StreamedMarkdown | null) => void
  ) {}

  update(markdown: string, streaming: boolean, smooth: boolean): void {
    if (!smooth || !(streaming || this.core)) {
      this.dispose();
      return;
    }
    this.core ??= new StreamingPacerCore();
    this.markdown = markdown;
    if (streaming) this.isStreaming = true;
    const time = now();
    if (this.core.update(markdown, streaming, smooth, time)) {
      this.isStreaming = false;
    }
    if (this.timer === undefined || !this.core.waiting(time)) this.reveal();
  }

  dispose(): void {
    if (!this.core) return;
    clearTimeout(this.timer);
    this.timer = undefined;
    this.core.dispose();
    this.core = null;
    this.isStreaming = false;
    this.shown = null;
    this.onChange(null);
  }

  private readonly reveal = (): void => {
    if (!this.core) return;
    clearTimeout(this.timer);
    this.timer = undefined;
    const time = now();
    if (this.core.drained(time)) this.isStreaming = false;
    this.show(this.markdown.slice(0, this.core.revealed(time)));
    if (this.core.waiting(time)) {
      this.timer = setTimeout(
        this.reveal,
        publishInterval(this.markdown.length)
      );
    }
  };

  private show(markdown: string): void {
    const streaming = this.isStreaming;
    if (
      markdown === this.shown?.markdown &&
      streaming === this.shown.streaming
    ) {
      return;
    }
    this.shown = { markdown, streaming };
    this.onChange(this.shown);
  }
}

export function usePacedMarkdown(
  source: StreamedMarkdown,
  smooth: boolean,
  isParserReady: boolean
): StreamedMarkdown {
  const { markdown, streaming } = source;
  const [paced, setPaced] = useState<StreamedMarkdown | null>(null);
  const [pacer] = useState(() => new StreamingPacer(setPaced));
  useLayoutEffect(() => {
    if (isParserReady) pacer.update(markdown, streaming, smooth);
  }, [pacer, markdown, streaming, smooth, isParserReady]);
  useLayoutEffect(() => () => pacer.dispose(), [pacer]);
  return paced && (streaming || paced.streaming) ? paced : source;
}

function now(): number {
  return performance.now() / 1000;
}
