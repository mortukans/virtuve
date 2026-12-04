/**
 * Garšas tests — hub. Start a new AI mood quiz for a meal (tonight/tomorrow),
 * choose how many questions, or jump back into the household's active test.
 * HOOKS RULE (a past build crashed on this): every hook runs before any early return.
 */
import React, { useEffect, useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';
import { router } from 'expo-router';
import { Ionicons } from '@expo/vector-icons';
import { useQuery } from '@tanstack/react-query';
import { aiTasteStart, getActiveTasteTest } from '@src/api/rpc';
import { qk } from '@src/api/queryClient';
import type { TasteSlot } from '@src/api/types';
import { useHouseholdCtx } from '@src/household/context';
import { useUserId } from '@src/auth/store';
import { useAction } from '@src/ui/useAction';
import {
  Button, Card, EmptyState, IconButton, Muted, Screen, SectionLabel, Segmented, Spinner,
} from '@src/ui/kit';
import { colors, spacing, type as t, withAlpha } from '@src/ui/theme';
import { L, tasteSlotLabel } from '@src/i18n/lv';
import { ensureTasteNotifications } from '@src/taste/notify';

const MIN_Q = 5;
const MAX_Q = 20;

export default function TasteHub() {
  const { activeId, isLoading: hhLoading } = useHouseholdCtx();
  const uid = useUserId();
  const [slot, setSlot] = useState<TasteSlot>('tonight');
  const [numQuestions, setNumQuestions] = useState(8);
  const { run, busy } = useAction();

  const active = useQuery({
    queryKey: activeId ? qk.activeTasteTest(activeId) : ['activeTasteTest', 'none'],
    queryFn: () => getActiveTasteTest(activeId as string),
    enabled: !!activeId,
  });

  useEffect(() => { void ensureTasteNotifications(); }, []);

  const head = (
    <View style={styles.header}>
      <IconButton icon="chevron-back" bg onPress={() => router.back()} />
      <Text style={styles.headerTitle} numberOfLines={1}>{L.taste.title}</Text>
      <View style={{ width: 44 }} />
    </View>
  );

  const start = () => {
    if (!activeId) return;
    void run(() => aiTasteStart(activeId, slot, numQuestions), {
      onDone: (res) => { if (res?.test?.id) router.push(`/taste/${res.test.id}`); },
    });
  };

  if (hhLoading) return <Screen><Spinner label={L.common.loading} /></Screen>;
  if (!activeId) {
    return (
      <Screen pad={false}>
        <View style={styles.body}>
          {head}
          <EmptyState
            icon="home-outline"
            title={L.home.noHousehold}
            action={L.home.createHousehold}
            onAction={() => router.push('/household/create')}
          />
        </View>
      </Screen>
    );
  }

  const open = active.data && active.data.status === 'open' ? active.data : null;
  const myAnswered = !!open?.answers.some((a) => a.voter === uid);

  return (
    <Screen pad={false}>
      <View style={styles.body}>
        {head}
        <Muted style={styles.intro}>{L.taste.intro}</Muted>

        {open ? (
          <Card raised onPress={() => router.push(`/taste/${open.id}`)} style={styles.activeCard}>
            <View style={styles.activeIcon}>
              <Ionicons name="sparkles" size={20} color={colors.accent} />
            </View>
            <View style={{ flex: 1 }}>
              <Text style={[t.tiny, { color: colors.accent }]}>{L.taste.activeLabel.toUpperCase()}</Text>
              <Text style={[t.bodyStrong, { marginTop: 2 }]} numberOfLines={1}>
                {open.created_by === uid ? L.taste.continueTest : L.taste.activeBody(open.created_by_name)}
              </Text>
              <Text style={[t.small, { marginTop: 1 }]}>{myAnswered ? L.taste.waiting : L.taste.yourTurn}</Text>
            </View>
            <Ionicons name="chevron-forward" size={18} color={colors.textFaint} />
          </Card>
        ) : null}

        <SectionLabel style={{ marginTop: spacing.xl, marginBottom: spacing.sm }}>{L.taste.newTest}</SectionLabel>

        <Text style={[t.small, { marginBottom: spacing.sm }]}>{L.taste.forWhen}</Text>
        <Segmented
          options={[
            { value: 'tonight' as TasteSlot, label: tasteSlotLabel.tonight },
            { value: 'tomorrow' as TasteSlot, label: tasteSlotLabel.tomorrow },
          ]}
          value={slot}
          onChange={setSlot}
        />

        <Text style={[t.small, { marginTop: spacing.xl, marginBottom: spacing.sm }]}>{L.taste.howMany}</Text>
        <Card style={styles.stepper}>
          <IconButton icon="remove" bg onPress={() => setNumQuestions((n) => Math.max(MIN_Q, n - 1))} />
          <View style={{ alignItems: 'center' }}>
            <Text style={t.h1}>{numQuestions}</Text>
            <Text style={t.small}>{L.taste.questionsCount(numQuestions)}</Text>
          </View>
          <IconButton icon="add" bg onPress={() => setNumQuestions((n) => Math.min(MAX_Q, n + 1))} />
        </Card>
        <Muted style={{ marginTop: spacing.xs }}>{L.taste.howManyHint}</Muted>

        <View style={{ flex: 1 }} />
        <Button
          label={busy ? L.taste.generating : L.taste.start}
          icon="sparkles"
          loading={busy}
          onPress={start}
          style={{ marginBottom: spacing.lg }}
        />
      </View>
    </Screen>
  );
}

const styles = StyleSheet.create({
  body: { flex: 1, paddingHorizontal: spacing.lg },
  header: { flexDirection: 'row', alignItems: 'center', paddingVertical: spacing.sm },
  headerTitle: { ...t.h2, flex: 1, textAlign: 'center' },
  intro: { marginTop: spacing.xs, marginBottom: spacing.md },
  activeCard: { flexDirection: 'row', alignItems: 'center', gap: spacing.md, borderColor: withAlpha(colors.accent, 0.45) },
  activeIcon: { width: 42, height: 42, borderRadius: 21, backgroundColor: withAlpha(colors.accent, 0.14), alignItems: 'center', justifyContent: 'center' },
  stepper: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', paddingVertical: spacing.md },
});
