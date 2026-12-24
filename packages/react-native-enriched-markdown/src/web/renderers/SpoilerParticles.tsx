import {
  useCallback,
  useEffect,
  useRef,
  useState,
  useSyncExternalStore,
  type CSSProperties,
} from 'react';
import { createPortal } from 'react-dom';
import { ParticleCanvas } from './particleCanvas';

interface SpoilerParticlesProps {
  concealed: boolean;
  color: string;
  density: number;
  speed: number;
  onUnavailable: () => void;
}

const CANVAS_STYLE: CSSProperties = {
  position: 'absolute',
  pointerEvents: 'none',
  userSelect: 'none',
};

const REDUCED_MOTION = '(prefers-reduced-motion: reduce)';

export function useSpoilerParticles(
  overlay: 'particles' | 'solid'
): [boolean, () => void] {
  const reducedMotion = useSyncExternalStore(
    subscribeReducedMotion,
    prefersReducedMotion,
    () => false
  );
  const [canvasFailed, setCanvasFailed] = useState(false);
  const fallBack = useCallback(() => setCanvasFailed(true), []);
  const enabled =
    overlay === 'particles' &&
    !reducedMotion &&
    !canvasFailed &&
    typeof CanvasRenderingContext2D !== 'undefined';
  return [enabled, fallBack];
}

export function SpoilerParticles({
  concealed,
  color,
  density,
  speed,
  onUnavailable,
}: SpoilerParticlesProps) {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const particlesRef = useRef<ParticleCanvas | null>(null);
  const [shadow, setShadow] = useState<ShadowRoot | null>(null);
  const [done, setDone] = useState(!concealed);
  const [wasConcealed, setWasConcealed] = useState(concealed);
  if (wasConcealed !== concealed) {
    setWasConcealed(concealed);
    setDone(false);
  }
  const attachShadow = useCallback((host: HTMLSpanElement | null) => {
    setShadow(host && (host.shadowRoot ?? host.attachShadow({ mode: 'open' })));
  }, []);

  useEffect(() => {
    const canvas = canvasRef.current;
    const spoiler = shadow?.host.parentElement;
    if (!canvas || !spoiler) return undefined;
    const options = { density, speed };
    if (concealed && !particlesRef.current?.fits(canvas, options)) {
      particlesRef.current = ParticleCanvas.create(canvas, spoiler, options);
      if (!particlesRef.current) {
        onUnavailable();
        return undefined;
      }
    }
    const particles = particlesRef.current;
    const finish = () => {
      particlesRef.current = null;
      setDone(true);
    };
    if (!concealed && !particles?.reveal()) {
      finish();
      return undefined;
    }
    return particles?.run(finish);
  }, [concealed, density, speed, onUnavailable, shadow]);

  if (done && !concealed) return null;
  return (
    <span ref={attachShadow} aria-hidden>
      {shadow &&
        createPortal(
          <canvas
            ref={canvasRef}
            width={0}
            height={0}
            style={{ ...CANVAS_STYLE, color }}
          />,
          shadow
        )}
    </span>
  );
}

function subscribeReducedMotion(onChange: () => void): () => void {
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
