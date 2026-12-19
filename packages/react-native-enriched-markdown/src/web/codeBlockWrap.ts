import { useCallback, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { resolveAccessibilityLabels } from '../accessibilityLabelDefaults';
import type {
  AccessibilityLabels,
  ResolvedAccessibilityLabels,
} from '../types/AccessibilityLabels';
import type { ASTNode, NodeAttributes } from './types';

export interface CodeBlockWrap {
  wrapped: ReadonlySet<ASTNode>;
  toggle: (node: ASTNode) => void;
  labels: ResolvedAccessibilityLabels['codeBlock'];
}

interface WrapState {
  indices: ReadonlySet<number>;
  markdown: string;
  ast: ASTNode | null;
}

const NO_NODES: ReadonlySet<ASTNode> = new Set();
const NO_ATTRIBUTES: NodeAttributes = {};
const UNWRAPPED: WrapState = { indices: new Set(), markdown: '', ast: null };

function keepsCodeBlockWrapState(previous: string, next: string): boolean {
  const cut = previous.lastIndexOf('\n');
  return cut < 0 || next.startsWith(previous.slice(0, cut));
}

function onlyTaskChecksDiffer(
  previous: ASTNode | null,
  next: ASTNode | null
): boolean {
  if (!previous || !next) return false;
  if (previous.type !== next.type || previous.content !== next.content) {
    return false;
  }
  const before = previous.attributes ?? NO_ATTRIBUTES;
  const after = next.attributes ?? NO_ATTRIBUTES;
  const keys = Object.keys({ ...before, ...after }) as (keyof NodeAttributes)[];
  if (keys.some((key) => key !== 'taskChecked' && before[key] !== after[key])) {
    return false;
  }
  const children = previous.children ?? [];
  const nextChildren = next.children ?? [];
  return (
    children.length === nextChildren.length &&
    children.every((child, index) =>
      onlyTaskChecksDiffer(child, nextChildren[index] ?? null)
    )
  );
}

function collectCodeBlocks(node: ASTNode, into: ASTNode[] = []): ASTNode[] {
  if (node.type === 'CodeBlock') {
    into.push(node);
  } else {
    node.children?.forEach((child) => collectCodeBlocks(child, into));
  }
  return into;
}

function sameNodes(a: ReadonlySet<ASTNode>, b: ReadonlySet<ASTNode>): boolean {
  return a.size === b.size && [...a].every((node) => b.has(node));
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
  const changed = state.markdown !== markdown || state.ast !== ast;
  if (indices.size > 0 && (!enabled || changed)) {
    const keeps =
      enabled &&
      (state.markdown === markdown ||
        keepsCodeBlockWrapState(state.markdown, markdown) ||
        onlyTaskChecksDiffer(state.ast, ast));
    indices = keeps ? indices : UNWRAPPED.indices;
    setState(keeps ? { indices, markdown, ast } : UNWRAPPED);
  }

  const kept = useRef(NO_NODES);
  const wrapped = useMemo(() => {
    const next =
      ast && indices.size > 0
        ? new Set(
            collectCodeBlocks(ast).filter((_, index) => indices.has(index))
          )
        : NO_NODES;
    if (!sameNodes(next, kept.current)) kept.current = next;
    return kept.current;
  }, [ast, indices]);

  const latest = useRef({ ast, markdown });
  useLayoutEffect(() => {
    latest.current = { ast, markdown };
  });

  const toggle = useCallback((node: ASTNode) => {
    const shown = latest.current;
    const index = shown.ast ? collectCodeBlocks(shown.ast).indexOf(node) : -1;
    if (index < 0) return;
    setState((current) => {
      const next = new Set(current.indices);
      if (!next.delete(index)) next.add(index);
      return next.size > 0 ? { indices: next, ...shown } : UNWRAPPED;
    });
  }, []);

  return useMemo(
    () => (enabled ? { wrapped, toggle, labels: { wrap, unwrap } } : undefined),
    [enabled, wrapped, toggle, wrap, unwrap]
  );
}
