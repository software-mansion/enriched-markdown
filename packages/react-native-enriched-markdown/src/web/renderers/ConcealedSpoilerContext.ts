import { createContext } from 'react';

/** True under a still-concealed spoiler: links and images there stay inert. */
export const ConcealedSpoilerContext = createContext(false);

/** True inside a link, so an image there stays link content (also through spoilers). */
export const InsideLinkContext = createContext(false);

/** True directly under a spoiler of images alone, where each image draws its own cover. */
export const ImageOnlySpoilerContext = createContext(false);

/**
 * Under a spoiler that draws particles: `onUnavailable` switches it to the solid
 * cover when a canvas can't be drawn, and `covered` is true while a concealed
 * spoiler around it already draws particles over it. Null under a spoiler with
 * the solid cover.
 */
export const SpoilerParticlesContext = createContext<{
  onUnavailable: () => void;
  covered: boolean;
} | null>(null);
