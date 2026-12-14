import { useMemo } from 'react';
import type { StreamingAnimation } from './types/sharedTextProps';
import { isDev } from './utils/isDev';

export type StreamingEffectType = 'none' | 'fade' | 'gradient';

/** `streamingConfig.animation` with its defaults filled in. */
export interface StreamingEffectOptions<Color = string> {
  type: StreamingEffectType;
  duration: number;
  length: number;
  startColor: Color | undefined;
  endColor: Color | undefined;
}

const PRESETS = new Set<string>(['fade', 'gradient', 'none']);
const warned = new Set<string>();

function isPreset(type: string): type is StreamingEffectType {
  return PRESETS.has(type);
}

export function streamingEffectOptions<Color>(
  animation: StreamingAnimation<Color> | undefined
): StreamingEffectOptions<Color> {
  const options = typeof animation === 'object' ? animation : undefined;
  const requested: string =
    options?.type ?? (typeof animation === 'string' ? animation : 'fade');
  // An effect this version does not know shows new content at once.
  if (!isPreset(requested) && isDev && !warned.has(requested)) {
    warned.add(requested);
    console.warn(
      `[react-native-enriched-markdown] Unknown streamingConfig.animation '${requested}'; showing new content without one.`
    );
  }
  const duration = options?.type === 'fade' ? (options.duration ?? 200) : 200;
  // A whole number of characters: the native prop is an Int32.
  const length = Math.round(
    options?.type === 'gradient' ? (options.length ?? 20) : 20
  );
  // A fade over no time, or a gradient over no characters, is no animation; the native props
  // still get numbers they can hold.
  const animates =
    duration > 0 &&
    Number.isFinite(duration) &&
    length > 0 &&
    Number.isFinite(length);
  return {
    type: animates && isPreset(requested) ? requested : 'none',
    duration: animates ? duration : 200,
    length: animates ? length : 20,
    startColor:
      options?.type === 'gradient'
        ? (options.startColor ?? undefined)
        : undefined,
    endColor:
      options?.type === 'gradient'
        ? (options.endColor ?? undefined)
        : undefined,
  };
}

/** streamingEffectOptions, kept while the options are the same: the animation object is often new each render. */
export function useStreamingEffectOptions<Color>(
  animation: StreamingAnimation<Color> | undefined
): StreamingEffectOptions<Color> {
  const options = typeof animation === 'object' ? animation : undefined;
  const type = options?.type ?? animation;
  const duration = options?.type === 'fade' ? options.duration : undefined;
  const gradient = options?.type === 'gradient' ? options : undefined;
  const length = gradient?.length;
  const startColor = gradient?.startColor;
  const endColor = gradient?.endColor;
  return useMemo(
    () =>
      streamingEffectOptions<Color>(
        type === 'fade'
          ? { type, duration }
          : type === 'gradient'
            ? { type, length, startColor, endColor }
            : (type as StreamingAnimation<Color> | undefined)
      ),
    [type, duration, length, startColor, endColor]
  );
}
