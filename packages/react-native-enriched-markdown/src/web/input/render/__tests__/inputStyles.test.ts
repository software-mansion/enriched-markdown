/**
 * @jest-environment jsdom
 */
import { ENRM_INPUT_CLASS, injectInputStyles } from '../inputStyles';
import { inputStyleVariables } from '../inputStyleVariables';

function rulesFor(selector: string): CSSStyleRule[] {
  return [...document.styleSheets]
    .flatMap((sheet) => [...sheet.cssRules])
    .filter(
      (rule): rule is CSSStyleRule =>
        rule instanceof CSSStyleRule && rule.selectorText === selector
    );
}

describe('input stylesheet', () => {
  beforeAll(() => injectInputStyles());

  // Switching thousands of laid-out lines from static to relative at once -
  // select-all into a list, or undoing out of one - cost Chromium seconds
  // of layout (undo of a select-all bullet list on 20k lines: 5.9 s, 0.2 s
  // with every line relative from the start). A block change must only
  // touch the block attributes.
  it('positions every line, whatever its block', () => {
    const lineRules = rulesFor(`.${ENRM_INPUT_CLASS} > *`);
    expect(
      lineRules.map((rule) => rule.style.getPropertyValue('position'))
    ).toContain('relative');

    const blockOnly = [...document.styleSheets]
      .flatMap((sheet) => [...sheet.cssRules])
      .filter(
        (rule): rule is CSSStyleRule =>
          rule instanceof CSSStyleRule &&
          rule.selectorText.includes('[data-') &&
          rule.style.getPropertyValue('position') !== ''
      )
      // Markers are absolutely positioned against their line; that is fine.
      .filter((rule) => !/::(before|after)$/.test(rule.selectorText));
    expect(blockOnly.map((rule) => rule.selectorText)).toEqual([]);
  });

  // Review §2.7.6: the stylesheet is injected after the app's, so typography
  // at class specificity would beat a consumer's className.
  it('sets the base typography at zero specificity', () => {
    const typography = rulesFor(`:where(.${ENRM_INPUT_CLASS})`);
    expect(
      typography.map((rule) => rule.style.getPropertyValue('font-size'))
    ).not.toContain('');
    const root = rulesFor(`.${ENRM_INPUT_CLASS}`);
    expect(
      root.map((rule) => rule.style.getPropertyValue('font-size'))
    ).toEqual(root.map(() => ''));
  });

  // Review §2.7.2: the link's underline rule came later and dropped it.
  it('draws both lines on a struck-through link', () => {
    expect(
      rulesFor(`.${ENRM_INPUT_CLASS} .enrm-link.enrm-strikethrough`).map(
        (rule) => rule.style.getPropertyValue('text-decoration')
      )
    ).toEqual(['var(--enrm-link-struck-decoration, underline line-through)']);
  });

  // Review §2.7.3: a fixed 14px box let "10." run into the text. The edge is
  // logical so an RTL line puts its number on the right.
  it('anchors ordered markers on their inline-end edge', () => {
    for (const depth of [0, 2]) {
      const [rule] = rulesFor(
        `.${ENRM_INPUT_CLASS} [data-block="ordered-list-item"][data-depth="${depth}"]::before`
      );
      expect(rule!.style.getPropertyValue('inset-inline-end')).not.toBe('');
      expect(rule!.style.getPropertyValue('right')).toBe('');
      expect(rule!.style.getPropertyValue('left')).toBe('');
    }
  });

  it('indents quote lines and draws their bar with logical properties for RTL', () => {
    const [line] = rulesFor(`.${ENRM_INPUT_CLASS} [data-block="blockquote"]`);
    expect(line!.style.getPropertyValue('padding-inline-start')).not.toBe('');
    expect(line!.style.getPropertyValue('padding-left')).toBe('');
    const [bar] = rulesFor(
      `.${ENRM_INPUT_CLASS} [data-block="blockquote"]::before`
    );
    expect(bar!.style.getPropertyValue('inset-inline-start')).not.toBe('');
    expect(bar!.style.getPropertyValue('left')).toBe('');
  });

  it('draws adjacent code lines as one box', () => {
    const line = `.${ENRM_INPUT_CLASS} > [data-block="code-block"]`;
    const [every] = rulesFor(line);
    expect(every!.style.getPropertyValue('background')).toContain(
      '--enrm-code-block-bg'
    );
    expect(every!.style.getPropertyValue('font-family')).toContain(
      '--enrm-code-block-font-family'
    );
    expect(every!.style.getPropertyValue('padding-inline')).toContain(
      '--enrm-code-block-padding'
    );
    expect(every!.style.getPropertyValue('padding-top')).toBe('');
    expect(every!.style.getPropertyValue('line-height')).toBe(
      'max(1lh, 1.5em)'
    );

    const [first] = rulesFor(
      `${line}:first-child, .${ENRM_INPUT_CLASS} > :not([data-block="code-block"]) + [data-block="code-block"]`
    );
    expect(first!.style.getPropertyValue('padding-top')).toContain(
      '--enrm-code-block-padding'
    );
    expect(first!.style.getPropertyValue('border-top-width')).toContain(
      '--enrm-code-block-border-width'
    );

    const [last] = rulesFor(`${line}:not(:has(+ [data-block="code-block"]))`);
    expect(last!.style.getPropertyValue('padding-bottom')).toContain(
      '--enrm-code-block-padding'
    );
    expect(last!.style.getPropertyValue('border-end-end-radius')).toContain(
      '--enrm-code-block-border-radius'
    );
  });

  it('draws a task item checkbox in its marker slot, filled once ticked', () => {
    const task = `.${ENRM_INPUT_CLASS} [data-block="task-list-item"]`;
    const [box] = rulesFor(`${task}::before`);
    expect(box!.style.getPropertyValue('width')).toContain(
      '--enrm-task-checkbox-size'
    );
    expect(box!.style.getPropertyValue('border')).toContain(
      '--enrm-task-border-color'
    );
    expect(box!.style.getPropertyValue('border-radius')).toContain(
      '--enrm-task-checkbox-border-radius'
    );

    const [nested] = rulesFor(`${task}[data-depth="1"]::before`);
    expect(nested!.style.getPropertyValue('inset-inline-start')).toContain(
      '18px + max(0px, 14px - var(--enrm-task-checkbox-size'
    );
    const [nestedLine] = rulesFor(`${task}[data-depth="1"]`);
    expect(
      nestedLine!.style.getPropertyValue('padding-inline-start')
    ).toContain('18px + max(18px, var(--enrm-task-checkbox-size');
    expect(nested!.style.getPropertyValue('left')).toBe('');

    const [filled] = rulesFor(`${task}[data-checked]::before`);
    expect(filled!.style.getPropertyValue('background')).toContain(
      '--enrm-task-checked-color'
    );
    const [checkmark] = rulesFor(`${task}[data-checked]::after`);
    expect(checkmark!.style.getPropertyValue('background')).toContain(
      '--enrm-task-checkmark-color'
    );
    expect(checkmark!.style.getPropertyValue('clip-path')).toMatch(
      /^polygon\(/
    );

    const [text] = rulesFor(`${task}[data-checked]`);
    expect(text!.style.getPropertyValue('color')).toBe(
      'var(--enrm-task-checked-text-color)'
    );
    expect(text!.style.getPropertyValue('text-decoration')).toBe(
      'var(--enrm-task-checked-decoration, none)'
    );
  });

  it('draws a rule across its line with its own margins', () => {
    const line = `.${ENRM_INPUT_CLASS} > [data-block="horizontal-rule"]`;
    const [spacing] = rulesFor(line);
    expect(spacing!.style.getPropertyValue('margin-top')).toBe(
      'var(--enrm-rule-margin-top, 8px)'
    );
    expect(spacing!.style.getPropertyValue('margin-bottom')).toBe(
      'var(--enrm-rule-margin-bottom, 8px)'
    );
    const [drawn] = rulesFor(`${line}::before`);
    expect(drawn!.style.getPropertyValue('inset-inline')).toBe('0');
    expect(drawn!.style.getPropertyValue('height')).toBe(
      'var(--enrm-rule-height, 1px)'
    );
    expect(drawn!.style.getPropertyValue('background')).toContain(
      '--enrm-rule-color'
    );
    const [mark] = rulesFor(`.${ENRM_INPUT_CLASS} .enrm-rule-mark`);
    expect(mark!.style.getPropertyValue('display')).toBe('inline');
  });

  it('indents and marks list lines with logical properties for RTL', () => {
    const [indent] = rulesFor(`.${ENRM_INPUT_CLASS} [data-depth="0"]`);
    expect(indent!.style.getPropertyValue('padding-inline-start')).not.toBe('');
    expect(indent!.style.getPropertyValue('padding-left')).toBe('');
    const [bullet] = rulesFor(
      `.${ENRM_INPUT_CLASS} [data-block="unordered-list-item"][data-depth="0"]::before`
    );
    expect(bullet!.style.getPropertyValue('inset-inline-start')).not.toBe('');
    expect(bullet!.style.getPropertyValue('left')).toBe('');
  });
});

describe('input style variables', () => {
  it('passes markdownStyle.thematicBreak to the rule', () => {
    expect(
      inputStyleVariables({
        thematicBreak: {
          color: '#f00',
          height: 2,
          marginTop: 4,
          marginBottom: 12,
        },
      })
    ).toEqual({
      '--enrm-rule-color': '#f00',
      '--enrm-rule-height': '2px',
      '--enrm-rule-margin-top': '4px',
      '--enrm-rule-margin-bottom': '12px',
    });
  });
});
