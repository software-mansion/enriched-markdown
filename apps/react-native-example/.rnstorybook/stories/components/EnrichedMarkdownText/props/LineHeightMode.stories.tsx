import React, { useState } from 'react';
import {
  Image,
  Platform,
  Pressable,
  ScrollView,
  StyleSheet,
  Text,
  View,
} from 'react-native';
import type { LayoutChangeEvent } from 'react-native';
import { EnrichedMarkdownText } from 'react-native-enriched-markdown';
import type { MarkdownStyle } from 'react-native-enriched-markdown';
import { storyMeta } from '../shared/storyMeta';
import type { TextStory } from '../shared/storyTypes';

// Each sample renders twice with the same font, lineHeight and letterSpacing: once as a
// React Native <Text>, the reference, and once as EnrichedMarkdownText. Guides are drawn every
// lineHeight. With lineHeightMode 'exact' the two frames should measure the same and their lines
// should sit on the same guides; with 'minimum' a lineHeight below the font's own line height
// grows every line, so the markdown frame comes out taller.

type Mode = 'minimum' | 'exact';

type Sample = {
  label: string;
  note?: string;
  markdown: string;
  text: React.ReactNode;
  block: 'h1' | 'paragraph';
  fontSize: number;
  lineHeight: number;
  fontWeight: '400' | '700';
  letterSpacing: number;
};

const IMAGE_URI = 'https://placehold.co/100x100/png?text=I';

// EnrichedMarkdownText's default inline code font and colors, and inline image size.
const inlineStyles = StyleSheet.create({
  code: {
    fontFamily: Platform.select({ ios: 'ui-monospace', default: 'monospace' }),
    color: '#E01E5A',
    backgroundColor: '#FDF2F4',
  },
  image: {
    width: 20,
    height: 20,
  },
});

const SAMPLES: Sample[] = [
  {
    label: 'Headline 40/40, letterSpacing -0.8',
    markdown: '# Display headlines sit on a tight grid',
    text: 'Display headlines sit on a tight grid',
    block: 'h1',
    fontSize: 40,
    lineHeight: 40,
    fontWeight: '700',
    letterSpacing: -0.8,
  },
  {
    label: 'Body 16/18, letterSpacing 1',
    markdown:
      'Body copy keeps a steady rhythm when every line is exactly as tall as its lineHeight.',
    text: 'Body copy keeps a steady rhythm when every line is exactly as tall as its lineHeight.',
    block: 'paragraph',
    fontSize: 16,
    lineHeight: 18,
    fontWeight: '400',
    letterSpacing: 1,
  },
  {
    label: 'Accents and descenders 40/40',
    note: 'Glyphs taller than an exact line overflow it, and at the edges of the frame they can be clipped, as they are in Text.',
    markdown: '# Ángel ÉÑÓ gjpqy Ångström',
    text: 'Ángel ÉÑÓ gjpqy Ångström',
    block: 'h1',
    fontSize: 40,
    lineHeight: 40,
    fontWeight: '700',
    letterSpacing: -0.8,
  },
  {
    label: 'Inline code 16/18, letterSpacing 1',
    note: "Inline code takes the paragraph's letterSpacing, as nested Text does.",
    markdown:
      'Call `measure()` once the layout settles, then `render()` on every frame.',
    text: (
      <>
        Call <Text style={inlineStyles.code}>measure()</Text> once the layout
        settles, then <Text style={inlineStyles.code}>render()</Text> on every
        frame.
      </>
    ),
    block: 'paragraph',
    fontSize: 16,
    lineHeight: 18,
    fontWeight: '400',
    letterSpacing: 1,
  },
  {
    label: 'Inline image 16/18',
    note: 'A paragraph holding an inline image keeps lineHeight as a floor, so the image is not clipped and the paragraph can come out taller than Text.',
    markdown: `An inline image ![placeholder](${IMAGE_URI}) sits in this paragraph, which wraps onto a second line.`,
    text: (
      <>
        An inline image{' '}
        <Image source={{ uri: IMAGE_URI }} style={inlineStyles.image} /> sits in
        this paragraph, which wraps onto a second line.
      </>
    ),
    block: 'paragraph',
    fontSize: 16,
    lineHeight: 18,
    fontWeight: '400',
    letterSpacing: 1,
  },
];

const Toggle = <T extends string>({
  label,
  options,
  value,
  onChange,
}: {
  label: string;
  options: readonly T[];
  value: T;
  onChange: (value: T) => void;
}) => (
  <View style={styles.toggleRow}>
    <Text style={styles.toggleLabel}>{label}</Text>
    {options.map((option) => (
      <Pressable
        key={option}
        accessibilityRole="button"
        accessibilityState={{ selected: option === value }}
        testID={`${label}-${option}`}
        onPress={() => onChange(option)}
        style={[styles.chip, option === value && styles.chipSelected]}
      >
        <Text
          style={[styles.chipText, option === value && styles.chipTextSelected]}
        >
          {option}
        </Text>
      </Pressable>
    ))}
  </View>
);

const Guides = ({ lineHeight }: { lineHeight: number }) => (
  <View pointerEvents="none" style={styles.guides}>
    {Array.from({ length: 12 }, (_, i) => (
      <View key={i} style={[styles.guide, { top: (i + 1) * lineHeight }]} />
    ))}
  </View>
);

const Frame = ({
  title,
  height,
  matches,
  lineHeight,
  onLayout,
  children,
}: {
  title: string;
  height: number | undefined;
  matches: boolean | undefined;
  lineHeight: number;
  onLayout: (event: LayoutChangeEvent) => void;
  children: React.ReactNode;
}) => (
  <View style={styles.frameWrap}>
    <View style={styles.frameHeader}>
      <Text style={styles.frameTitle}>{title}</Text>
      <Text
        style={[
          styles.frameHeight,
          matches === true && styles.match,
          matches === false && styles.mismatch,
        ]}
      >
        {height === undefined ? '…' : `${height.toFixed(1)} pt`}
        {matches === undefined ? '' : matches ? '  = Text' : '  ≠ Text'}
      </Text>
    </View>
    <View style={styles.frame}>
      <View onLayout={onLayout}>{children}</View>
      <Guides lineHeight={lineHeight} />
    </View>
  </View>
);

const SampleComparison = ({
  sample,
  mode,
  letterSpacingOn,
}: {
  sample: Sample;
  mode: Mode;
  letterSpacingOn: boolean;
}) => {
  const [textHeight, setTextHeight] = useState<number>();
  const [markdownHeight, setMarkdownHeight] = useState<number>();
  const letterSpacing = letterSpacingOn ? sample.letterSpacing : 0;
  const typography = {
    fontSize: sample.fontSize,
    lineHeight: sample.lineHeight,
    fontWeight: sample.fontWeight,
    letterSpacing,
  };
  const blockStyle = {
    ...typography,
    color: '#111',
    marginTop: 0,
    marginBottom: 0,
    lineHeightMode: mode,
  };
  const markdownStyle: MarkdownStyle = {
    ...(sample.block === 'h1' ? { h1: blockStyle } : { paragraph: blockStyle }),
    // Nested Text takes its paragraph's font size, so inline code gets the same.
    code: { fontSize: sample.fontSize },
  };
  const matches =
    textHeight === undefined || markdownHeight === undefined
      ? undefined
      : Math.abs(textHeight - markdownHeight) < 0.5;

  return (
    <View style={styles.sample}>
      <Text style={styles.sampleLabel}>{sample.label}</Text>
      {sample.note !== undefined && (
        <Text style={styles.sampleNote}>{sample.note}</Text>
      )}
      <Frame
        title="React Native <Text>"
        height={textHeight}
        matches={undefined}
        lineHeight={sample.lineHeight}
        onLayout={(e) => setTextHeight(e.nativeEvent.layout.height)}
      >
        <Text style={[styles.text, typography]}>{sample.text}</Text>
      </Frame>
      <Frame
        title={`EnrichedMarkdownText (${mode})`}
        height={markdownHeight}
        matches={matches}
        lineHeight={sample.lineHeight}
        onLayout={(e) => setMarkdownHeight(e.nativeEvent.layout.height)}
      >
        <EnrichedMarkdownText
          markdown={sample.markdown}
          markdownStyle={markdownStyle}
        />
      </Frame>
    </View>
  );
};

const LineHeightModeComparison = () => {
  const [mode, setMode] = useState<Mode>('exact');
  const [letterSpacing, setLetterSpacing] = useState<'on' | 'off'>('on');
  return (
    <ScrollView contentContainerStyle={styles.container}>
      <Text style={styles.title}>lineHeightMode & letterSpacing</Text>
      <Text style={styles.description}>
        Guides are drawn every lineHeight. In 'exact' mode EnrichedMarkdownText
        lays lines out like React Native Text.
      </Text>
      <Toggle
        label="lineHeightMode"
        options={['minimum', 'exact'] as const}
        value={mode}
        onChange={setMode}
      />
      <Toggle
        label="letterSpacing"
        options={['off', 'on'] as const}
        value={letterSpacing}
        onChange={setLetterSpacing}
      />
      {SAMPLES.map((sample) => (
        <SampleComparison
          key={sample.label}
          sample={sample}
          mode={mode}
          letterSpacingOn={letterSpacing === 'on'}
        />
      ))}
    </ScrollView>
  );
};

export default storyMeta('Props', 'Line Height Mode');

export const Default: TextStory = {
  // `markdown` satisfies the component-prop type; each sample renders its own.
  args: { markdown: SAMPLES.map((sample) => sample.markdown).join('\n\n') },
  render: () => <LineHeightModeComparison />,
};

const styles = StyleSheet.create({
  container: {
    padding: 16,
    gap: 12,
  },
  title: {
    fontSize: 20,
    fontWeight: '700',
  },
  description: {
    fontSize: 14,
    color: '#555',
  },
  toggleRow: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 8,
  },
  toggleLabel: {
    width: 110,
    fontSize: 13,
    color: '#333',
  },
  chip: {
    paddingHorizontal: 12,
    paddingVertical: 6,
    borderRadius: 14,
    borderWidth: 1,
    borderColor: '#888',
  },
  chipSelected: {
    backgroundColor: '#111',
    borderColor: '#111',
  },
  chipText: {
    fontSize: 13,
    color: '#111',
  },
  chipTextSelected: {
    color: 'white',
  },
  sample: {
    gap: 8,
    marginTop: 8,
  },
  sampleLabel: {
    fontSize: 15,
    fontWeight: '600',
  },
  sampleNote: {
    fontSize: 13,
    color: '#555',
  },
  frameWrap: {
    gap: 4,
  },
  frameHeader: {
    flexDirection: 'row',
    justifyContent: 'space-between',
  },
  frameTitle: {
    fontSize: 12,
    color: '#888',
  },
  frameHeight: {
    fontSize: 12,
    color: '#888',
    fontVariant: ['tabular-nums'],
  },
  match: {
    color: '#1a7f37',
    fontWeight: '600',
  },
  mismatch: {
    color: '#cf222e',
    fontWeight: '600',
  },
  frame: {
    borderWidth: 1,
    borderColor: '#d0d7de',
    backgroundColor: 'white',
  },
  guides: {
    position: 'absolute',
    top: 0,
    right: 0,
    bottom: 0,
    left: 0,
    overflow: 'hidden',
  },
  guide: {
    position: 'absolute',
    left: 0,
    right: 0,
    height: 1,
    backgroundColor: 'rgba(255, 77, 79, 0.6)',
  },
  text: {
    color: '#111',
  },
});
