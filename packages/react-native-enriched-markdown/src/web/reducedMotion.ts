const REDUCED_MOTION = '(prefers-reduced-motion: reduce)';

export function subscribeReducedMotion(onChange: () => void): () => void {
  const query = reducedMotionQuery();
  query?.addEventListener('change', onChange);
  return () => query?.removeEventListener('change', onChange);
}

export function prefersReducedMotion(): boolean {
  return reducedMotionQuery()?.matches ?? false;
}

let cachedQuery: {
  matchMedia: Window['matchMedia'];
  query: MediaQueryList;
} | null = null;

function reducedMotionQuery(): MediaQueryList | null {
  if (
    typeof window === 'undefined' ||
    typeof window.matchMedia !== 'function'
  ) {
    return null;
  }
  if (cachedQuery?.matchMedia !== window.matchMedia) {
    cachedQuery = {
      matchMedia: window.matchMedia,
      query: window.matchMedia(REDUCED_MOTION),
    };
  }
  return cachedQuery.query;
}
