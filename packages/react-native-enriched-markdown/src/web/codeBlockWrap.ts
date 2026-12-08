import { useCallback, useMemo, useState } from 'react';
import { resolveAccessibilityLabels } from '../accessibilityLabelDefaults';
import type {
  AccessibilityLabels,
  ResolvedAccessibilityLabels,
} from '../types/AccessibilityLabels';
import type { ASTNode } from './types';

export interface CodeBlockWrap {
  wrapped: ReadonlySet<ASTNode>;
  toggle: (node: ASTNode) => void;
  labels: ResolvedAccessibilityLabels['codeBlock'];
}

interface WrapState {
  indices: ReadonlySet<number>;
  markdown: string;
}

const NO_NODES: ReadonlySet<ASTNode> = new Set();
const UNWRAPPED: WrapState = { indices: new Set(), markdown: '' };

function keepsCodeBlockWrapState(previous: string, next: string): boolean {
  const cut = previous.lastIndexOf('\n');
  return cut < 0 || next.startsWith(previous.slice(0, cut));
}

function collectCodeBlocks(node: ASTNode, into: ASTNode[] = []): ASTNode[] {
  if (node.type === 'CodeBlock') {
    into.push(node);
  } else {
    node.children?.forEach((child) => collectCodeBlocks(child, into));
  }
  return into;
}

export function useCodeBlockWrap(
  ast: ASTNode | null,
  markdown: string,
  enabled: boolean,
  accessibilityLabels: AccessibilityLabels | undefined
): CodeBlockWrap | undefined {
  const [state, setState] = useState(UNWRAPPED);
  const { wrap, unwrap } =
    resolveAccessibilityLabels(accessibilityLabels).codeBlock;

  let indices = state.indices;
  if (indices.size > 0 && (!enabled || state.markdown !== markdown)) {
    const keeps = enabled && keepsCodeBlockWrapState(state.markdown, markdown);
    indices = keeps ? indices : UNWRAPPED.indices;
    setState(keeps ? { indices, markdown } : UNWRAPPED);
  }

  const wrapped = useMemo(() => {
    if (!ast || indices.size === 0) return NO_NODES;
    return new Set(
      collectCodeBlocks(ast).filter((_, index) => indices.has(index))
    );
  }, [ast, indices]);

  const toggle = useCallback(
    (node: ASTNode) => {
      const index = ast ? collectCodeBlocks(ast).indexOf(node) : -1;
      if (index < 0) return;
      setState((current) => {
        const next = new Set(current.indices);
        if (!next.delete(index)) next.add(index);
        return next.size > 0 ? { indices: next, markdown } : UNWRAPPED;
      });
    },
    [ast, markdown]
  );

  return useMemo(
    () => (enabled ? { wrapped, toggle, labels: { wrap, unwrap } } : undefined),
    [enabled, wrapped, toggle, wrap, unwrap]
  );
}
