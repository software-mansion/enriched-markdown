export type NormalizedMarkdownShortcuts = {
  heading: boolean;
  unorderedList: boolean;
  orderedList: boolean;
  blockquote: boolean;
  admonition: boolean;
  codeBlock: boolean;
  taskList: boolean;
};

const OFF: NormalizedMarkdownShortcuts = {
  heading: false,
  unorderedList: false,
  orderedList: false,
  blockquote: false,
  admonition: false,
  codeBlock: false,
  taskList: false,
};

// Validated per leaf rather than trusted from the prop type: `getBoolean` on the
// Android side throws on a missing or non-boolean field, and a null root would
// crash JS on property access.
const flag = (raw: unknown): boolean =>
  typeof raw === 'boolean' ? raw : false;

export const normalizeMarkdownShortcuts = (
  raw: unknown
): NormalizedMarkdownShortcuts => {
  if (typeof raw === 'boolean') {
    return {
      heading: raw,
      unorderedList: raw,
      orderedList: raw,
      blockquote: raw,
      admonition: raw,
      codeBlock: raw,
      taskList: raw,
    };
  }
  if (typeof raw !== 'object' || raw === null) {
    return OFF;
  }
  const obj = raw as {
    heading?: unknown;
    unorderedList?: unknown;
    orderedList?: unknown;
    blockquote?: unknown;
    admonition?: unknown;
    codeBlock?: unknown;
    taskList?: unknown;
  };
  return {
    heading: flag(obj.heading),
    unorderedList: flag(obj.unorderedList),
    orderedList: flag(obj.orderedList),
    blockquote: flag(obj.blockquote),
    admonition: flag(obj.admonition),
    codeBlock: flag(obj.codeBlock),
    taskList: flag(obj.taskList),
  };
};
