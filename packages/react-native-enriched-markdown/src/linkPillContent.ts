import type { LinkPillContentInternal } from './EnrichedMarkdownNativeComponent';
import { normalizeColor } from './normalizeColor';
import type { LinkPillContent } from './types/linkPill';

// Native-only (the web build reads `linkPillContent` directly). Kept out of
// `linkVariantUtils.ts`, which the web build shares, because colors here go
// through `react-native`'s `processColor`.

/** Flattens `linkPillContent` for native; sorted so equal maps produce the same array. */
export function normalizeLinkPillContent(
  content: Record<string, LinkPillContent> | undefined
): LinkPillContentInternal[] | undefined {
  if (!content) return undefined;
  return Object.entries(content)
    .map(([url, { label, iconUri, iconTintColor }]) => ({
      url,
      label: label ?? '',
      iconUri: iconUri ?? '',
      iconTintColor: normalizeColor(iconTintColor),
    }))
    .sort((a, b) => (a.url < b.url ? -1 : a.url > b.url ? 1 : 0));
}

type NativeLinkPillContent = ReturnType<typeof normalizeLinkPillContent>;

/** Whether two flattened `linkPillContent` arrays hold the same entries. */
export function isLinkPillContentEqual(
  a: NativeLinkPillContent,
  b: NativeLinkPillContent
): boolean {
  if (a === b) return true;
  if (!a || !b || a.length !== b.length) return false;
  return a.every((entry, index) => {
    const other = b[index]!;
    return (
      entry.url === other.url &&
      entry.label === other.label &&
      entry.iconUri === other.iconUri &&
      entry.iconTintColor === other.iconTintColor
    );
  });
}
