import { useState } from 'react';
import type { Styles } from '../styles';
import {
  CODE_BLOCK_ICON_STROKE_WIDTH,
  CODE_BLOCK_ICON_VIEWBOX,
} from './codeBlockIcons';

interface CodeBlockHeaderButtonProps {
  styles: Styles;
  label: string;
  icon: string;
  roundCaps?: boolean;
  active?: boolean;
  disabled?: boolean;
  onPress: () => void;
}

export function CodeBlockHeaderButton({
  styles,
  label,
  icon,
  roundCaps = false,
  active = false,
  disabled = false,
  onPress,
}: CodeBlockHeaderButtonProps) {
  const [pressed, setPressed] = useState(false);
  const release = () => setPressed(false);
  const style = disabled
    ? styles.codeBlockHeaderButtonDisabled
    : pressed
      ? styles.codeBlockHeaderButtonPressed
      : styles.codeBlockHeaderButton;

  return (
    <button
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
