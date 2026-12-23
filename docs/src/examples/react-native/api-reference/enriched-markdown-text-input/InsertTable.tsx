import { useRef, useState } from 'react';
import { View, Button, StyleSheet, useColorScheme } from 'react-native';
import {
  EnrichedMarkdownTextInput,
  type EnrichedMarkdownTextInputInstance,
  type StyleState,
} from 'react-native-enriched-markdown';
import { defaultInputColors, defaultInputMarkdownStyle } from './theme';

export default function App() {
  const isDark = useColorScheme() === 'dark';
  const ref = useRef<EnrichedMarkdownTextInputInstance>(null);
  const [state, setState] = useState<StyleState | null>(null);
  const inTable = !!state?.table.isActive;
  const centered = state?.table.alignment === 'center';

  return (
    <View style={styles.container}>
      <EnrichedMarkdownTextInput
        markdownStyle={defaultInputMarkdownStyle(isDark)}
        ref={ref}
        defaultValue={
          'Trip budget\n\n| Item | Cost |\n| --- | --: |\n| Train | 40 |\n| Hotel | 120 |'
        }
        onChangeState={setState}
        style={{ ...styles.input, ...defaultInputColors(isDark) }}
      />
      <View style={styles.toolbar}>
        <Button
          title="Table"
          disabled={inTable}
          onPress={() => ref.current?.insertTable(2, 2)}
        />
        <Button
          title="+ Row"
          disabled={!inTable}
          onPress={() => ref.current?.insertTableRow()}
        />
        <Button
          title="+ Column"
          disabled={!inTable}
          onPress={() => ref.current?.insertTableColumn()}
        />
        <Button
          title="- Row"
          disabled={!inTable}
          onPress={() => ref.current?.removeTableRow()}
        />
        <Button
          title="- Column"
          disabled={!inTable}
          onPress={() => ref.current?.removeTableColumn()}
        />
        <Button
          title="Center"
          disabled={!inTable}
          color={centered ? 'green' : 'gray'}
          onPress={() =>
            ref.current?.setTableColumnAlignment(centered ? 'none' : 'center')
          }
        />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  container: { gap: 8 },
  input: { fontSize: 18, padding: 12, minHeight: 190 },
  toolbar: { flexDirection: 'row', flexWrap: 'wrap', gap: 8 },
});
