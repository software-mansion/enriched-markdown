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

  return (
    <View style={styles.container}>
      <EnrichedMarkdownTextInput
        markdownStyle={defaultInputMarkdownStyle(isDark)}
        ref={ref}
        defaultValue={
          'Packing list\n- [x] Passport\n- [ ] Charger\n- [ ] Snacks'
        }
        onChangeState={setState}
        style={{ ...styles.input, ...defaultInputColors(isDark) }}
      />
      <View style={styles.toolbar}>
        <Button
          title="Task list"
          color={state?.taskList.isActive ? 'green' : 'gray'}
          onPress={() => ref.current?.toggleTaskList()}
        />
        <Button
          title="Tick"
          color={state?.taskList.checked ? 'green' : 'gray'}
          onPress={() => ref.current?.toggleTaskListItemChecked()}
        />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  container: { gap: 8 },
  input: { fontSize: 18, padding: 12, minHeight: 150 },
  toolbar: { flexDirection: 'row', gap: 8 },
});
