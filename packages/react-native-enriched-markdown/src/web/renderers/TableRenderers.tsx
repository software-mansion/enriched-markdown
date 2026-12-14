import type { RendererProps, RendererMap } from '../types';
import { tableBodyRowStyle } from '../styles';
import { arrivingBlockRef } from '../utils';

function TableRenderer({
  node,
  styles,
  parentType,
  capabilities,
  renderChildren,
}: RendererProps) {
  return (
    <div
      ref={arrivingBlockRef({ parentType, capabilities })}
      style={styles.tableWrapper}
    >
      <div style={styles.tableFrame}>
        <table style={styles.table}>{renderChildren(node)}</table>
      </div>
    </div>
  );
}

function TableHeadRenderer({ node, renderChildren }: RendererProps) {
  return <thead>{renderChildren(node)}</thead>;
}

// Renders <tr> directly instead of delegating to TableRowRenderer because
// zebra-striping requires the row index, which renderChildren doesn't provide.
function TableBodyRenderer({
  node,
  style,
  capabilities,
  renderChildren,
}: RendererProps) {
  return (
    <tbody>
      {node.children?.map((rowNode, rowIndex) => (
        <tr
          key={`row-${rowIndex}`}
          ref={capabilities.animator?.row(rowNode)}
          style={tableBodyRowStyle(style, rowIndex)}
        >
          {renderChildren(rowNode)}
        </tr>
      ))}
    </tbody>
  );
}

function TableRowRenderer({ node, renderChildren }: RendererProps) {
  return <tr>{renderChildren(node)}</tr>;
}

function TableHeaderCellRenderer({
  node,
  styles,
  capabilities,
  renderChildren,
}: RendererProps) {
  return (
    <th
      style={styles.tableHeaderCell[node.attributes?.align ?? 'default']}
      dir={capabilities.blockDir}
    >
      {renderChildren(node)}
    </th>
  );
}

function TableCellRenderer({
  node,
  styles,
  capabilities,
  renderChildren,
}: RendererProps) {
  return (
    <td
      style={styles.tableCell[node.attributes?.align ?? 'default']}
      dir={capabilities.blockDir}
    >
      {renderChildren(node)}
    </td>
  );
}

export const tableRenderers: RendererMap = {
  Table: TableRenderer,
  TableHead: TableHeadRenderer,
  TableBody: TableBodyRenderer,
  TableRow: TableRowRenderer,
  TableHeaderCell: TableHeaderCellRenderer,
  TableCell: TableCellRenderer,
};
