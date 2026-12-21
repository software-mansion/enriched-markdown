// The fence's first word is the language, and a backtick would end the fence.
export function toCodeBlockLanguage(value: string): string {
  return value.replace(/`/g, '').trim().split(/\s/, 1)[0]!;
}
