/**
 * Five-point taste scale: Noteikti nē · Drīzāk nē · Nezinu · Drīzāk jā · Noteikti jā
 * (values −2…+2). Graded from paprika (nē) through muted (nezinu) to herb (jā),
 * with the two ends drawn largest. The selected option's label shows in the centre.
 */
import React from 'react';
import { Pressable, StyleSheet, Text, View } from 'react-native';
import { colors, spacing, type as t, withAlpha } from '@src/ui/theme';
import { tap } from '@src/ui/haptics';
import { L } from '@src/i18n/lv';

const OPTIONS: { v: number; tint: string; size: number; label: string }[] = [
  { v: -2, tint: colors.paprika, size: 54, label: L.taste.scale.no2 },
  { v: -1, tint: colors.paprika, size: 44, label: L.taste.scale.no1 },
  { v: 0, tint: colors.textMuted, size: 38, label: L.taste.scale.mid },
  { v: 1, tint: colors.herb, size: 44, label: L.taste.scale.yes1 },
  { v: 2, tint: colors.herb, size: 54, label: L.taste.scale.yes2 },
];

export function LikertScale({ value, onChange }: { value: number | null; onChange: (v: number) => void }) {
  const selected = OPTIONS.find((o) => o.v === value) ?? null;
  return (
    <View>
      <View style={styles.row}>
        {OPTIONS.map((o) => {
          const on = o.v === value;
          return (
            <Pressable
              key={o.v}
              onPress={() => { tap(); onChange(o.v); }}
              hitSlop={6}
              accessibilityRole="button"
              accessibilityState={{ selected: on }}
              accessibilityLabel={o.label}
              style={({ pressed }) => pressed && { opacity: 0.8 }}
            >
              <View
                style={[
                  styles.dot,
                  { width: o.size, height: o.size, borderRadius: o.size / 2, borderColor: o.tint },
                  on ? { backgroundColor: o.tint } : { backgroundColor: withAlpha(o.tint, 0.12) },
                ]}
              />
            </Pressable>
          );
        })}
      </View>
      <View style={styles.ends}>
        <Text style={[t.tiny, { color: colors.paprika }]}>{L.common.no}</Text>
        <Text style={[t.small, { color: selected ? colors.text : colors.textFaint, fontWeight: '600' }]} numberOfLines={1}>
          {selected ? selected.label : '·'}
        </Text>
        <Text style={[t.tiny, { color: colors.herb }]}>{L.common.yes}</Text>
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  row: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', paddingHorizontal: spacing.xs },
  dot: { borderWidth: 2 },
  ends: { flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center', marginTop: spacing.sm },
});
