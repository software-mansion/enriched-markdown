import {
  useEffect,
  useImperativeHandle,
  useRef,
  useState,
  type Ref,
} from 'react';
import {
  CODE_BLOCK_HEADER_PRESSED_OPACITY,
  CODE_BLOCK_HEADER_RELEASE_MS,
  type Styles,
} from '../styles';
import {
  CODE_BLOCK_ICON_STROKE_WIDTH,
  CODE_BLOCK_ICON_VIEWBOX,
} from './codeBlockIcons';
import { prefersReducedMotion } from './SpoilerParticles';

interface CodeBlockHeaderButtonProps {
  styles: Styles;
  label: string;
  icon: string;
  roundCaps?: boolean;
  active?: boolean;
  disabled?: boolean;
  fadeInRef?: Ref<() => void>;
  onPress: () => void;
}

export function CodeBlockHeaderButton({
  styles,
  label,
  icon,
  roundCaps = false,
  active = false,
  disabled = false,
  fadeInRef,
  onPress,
}: CodeBlockHeaderButtonProps) {
  const [pressed, setPressed] = useState(false);
  const release = () => setPressed(false);
  const buttonRef = useRef<HTMLButtonElement>(null);
  const fadeRef = useRef<Animation | undefined>(undefined);
  const dimmed = pressed || disabled;

  useImperativeHandle(
    fadeInRef,
    () => () => {
      if (dimmed || prefersReducedMotion()) return;
      fadeRef.current = buttonRef.current?.animate?.(
        [{ opacity: CODE_BLOCK_HEADER_PRESSED_OPACITY }, { opacity: 1 }],
        { duration: CODE_BLOCK_HEADER_RELEASE_MS, easing: 'ease-out' }
      );
    },
    [dimmed]
  );

  useEffect(() => {
    if (dimmed) fadeRef.current?.cancel();
  }, [dimmed]);

  const style = disabled
    ? styles.codeBlockHeaderButtonDisabled
    : pressed
      ? styles.codeBlockHeaderButtonPressed
      : styles.codeBlockHeaderButton;

  return (
    <button
      ref={buttonRef}
      type="button"
      style={style}
      aria-label={label}
      disabled={disabled}
      onClick={onPress}
      onPointerDown={() => setPressed(true)}
      onPointerUp={release}
      onPointerLeave={release}
      onPointerCancel={release}
      onKeyDown={(event) => {
        if (event.key === 'Enter' || event.key === ' ') {
          setPressed(true);
        }
      }}
      onKeyUp={release}
      onBlur={release}
    >
      <svg
        viewBox={`0 0 ${CODE_BLOCK_ICON_VIEWBOX} ${CODE_BLOCK_ICON_VIEWBOX}`}
        fill="none"
        stroke="currentColor"
        strokeWidth={CODE_BLOCK_ICON_STROKE_WIDTH}
        strokeLinecap={roundCaps ? 'round' : undefined}
        strokeLinejoin="round"
        style={
          active ? styles.codeBlockHeaderIconActive : styles.codeBlockHeaderIcon
        }
        aria-hidden="true"
      >
        <path d={icon} />
      </svg>
    </button>
  );
}
