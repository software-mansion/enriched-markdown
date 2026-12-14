import type { ASTNode, NodeType } from './types';

export interface TextPosition {
  start: number;
  codeStart?: number;
}

export interface TextSegment {
  firstBlock: number;
  text: string;
  positions: Map<ASTNode, TextPosition>;
}

export interface StreamingText {
  segments: TextSegment[];
  endsWithText: boolean;
}

const OBJECT_REPLACEMENT = '￼';

const OWN_SEGMENT = new Set<NodeType>([
  'Table',
  'LatexMathDisplay',
  'CodeBlock',
  'Blockquote',
  'Admonition',
  'Video',
]);

const OBJECTS = new Set<NodeType>([
  'Image',
  'Video',
  'LatexMathInline',
  'LatexMathDisplay',
  'ThematicBreak',
]);

const STARTS_LINE = new Set<NodeType>([
  'Paragraph',
  'Heading',
  'ListItem',
  'CodeBlock',
  'TableCell',
  'TableHeaderCell',
  'Video',
  'LatexMathDisplay',
  'ThematicBreak',
]);

class SegmentBuilder implements TextSegment {
  text = '';
  readonly positions = new Map<ASTNode, TextPosition>();
  private startsLine = true;

  constructor(readonly firstBlock: number) {}

  append(node: ASTNode, codeStart?: number): void {
    if (STARTS_LINE.has(node.type) && !this.startsLine) this.write('\n');
    const start = this.text.length;
    this.positions.set(node, { start, codeStart });
    if (node.type === 'ListItem') {
      this.write(OBJECT_REPLACEMENT);
      this.startsLine = true;
    }
    if (OBJECTS.has(node.type)) {
      this.write(OBJECT_REPLACEMENT);
    } else if (node.type === 'LineBreak') {
      this.write('\n');
    } else if (node.type === 'SoftBreak') {
      this.write(' ');
    } else if (node.content !== undefined) {
      this.write(node.content);
    } else {
      const childCodeStart = node.type === 'Code' ? start : codeStart;
      node.children?.forEach((child) => this.append(child, childCodeStart));
    }
  }

  private write(text: string): void {
    if (text === '') return;
    this.text += text;
    this.startsLine = text.endsWith('\n');
  }
}

export function collectStreamingText(root: ASTNode): StreamingText {
  const segments: SegmentBuilder[] = [];
  let current: SegmentBuilder | null = null;
  root.children?.forEach((child, index) => {
    if (OWN_SEGMENT.has(child.type)) {
      current = null;
      return;
    }
    if (!current) {
      current = new SegmentBuilder(index);
      segments.push(current);
    }
    current.append(child);
  });
  return { segments, endsWithText: current !== null };
}
