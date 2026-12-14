import { useMemo } from 'react';
import { processColor } from 'react-native';
import type { ColorValue, ProcessedColorValue } from 'react-native';
import {
  streamingEffectOptions,
  useStreamingEffectOptions,
  type StreamingEffectOptions,
} from './streamingEffectOptions';
import type { StreamingAnimation } from './types/MarkdownTextProps';

/** `streamingConfig.animation` as the native views take it. */
export interface NormalizedStreamingEffects {
  animation: string;
  animationDuration: number;
  animationLength: number;
  animationStartColor: ProcessedColorValue | null | undefined;
  animationEndColor: ProcessedColorValue | null | undefined;
}

export function normalizeStreamingEffects(
  animation: StreamingAnimation | undefined
): NormalizedStreamingEffects {
  return nativeEffects(streamingEffectOptions(animation));
}

/** Kept while the options are the same: processColor makes a new object for a PlatformColor each call. */
export function useStreamingEffects(
  animation: StreamingAnimation | undefined
): NormalizedStreamingEffects {
  const options = useStreamingEffectOptions(animation);
  return useMemo(() => nativeEffects(options), [options]);
}

function nativeEffects({
  type,
  duration,
  length,
  startColor,
  endColor,
}: StreamingEffectOptions<ColorValue>): NormalizedStreamingEffects {
  return {
    animation: type,
    animationDuration: duration,
    animationLength: length,
    // Colors nested in a prop are not processed for native on their own.
    animationStartColor:
      startColor != null ? processColor(startColor) : undefined,
    animationEndColor: endColor != null ? processColor(endColor) : undefined,
  };
}
