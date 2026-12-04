/**
 * Garšas tests — take the quiz, then see the single recommended meal.
 *
 * Phases (derived, not a state machine): revealed → result · not answered (or
 * editing) → the 5-point question form · answered & waiting → reveal/wait.
 * HOOKS RULE: every hook runs before any early return.
 */
import React, { useEffect, useState } from 'react';
import { ScrollView, StyleSheet, Text, View } from 'react-native';
import { router, useLocalSearchParams } from 'expo-router';
import { Ionicons } from '@expo/vector-icons';
import { useQuery } from '@tanstack/react-query';
import { addMissingFromRecipe, aiTasteResult, getTasteTest, submitTasteAnswers } from '@src/api/rpc';
import { qk, queryClient } from '@src/api/queryClient';
import { useHouseholdCtx } from '@src/household/context';
import { useUserId } from '@src/auth/store';
import { useAction } from '@src/ui/useAction';
import {
  Avatar, Button, Card, EmptyState, IconButton, Muted, Pill, Row, Screen, SectionLabel, Spinner, Title,
} from '@src/ui/kit';
import { colors, radius, spacing, type as t, withAlpha } from '@src/ui/theme';
import { L, tasteSlotLabel } from '@src/i18n/lv';
import { LikertScale } from '@src/taste/LikertScale';
import { RecipeImage } from '@src/meals/RecipeImage';
import { ensureTasteNotifications } from '@src/taste/notify';
import { success } from '@src/ui/haptics';

export default function TasteTestScreen() {
  const { testId } = useLocalSearchParams<{ testId: string }>();
  const id = String(testId);
  const { activeId } = useHouseholdCtx();
  const uid = useUserId();

  const [answers, setAnswers] = useState<(number | null)[]>([]);
  const [editing, setEditing] = useState(false);
  const [addedMsg, setAddedMsg] = useState<string | null>(null);

  const { run: runSubmit, busy: submitBusy } = useAction();
  const { run: runReveal, busy: revealBusy } = useAction();
  const { run: runAdd, busy: addBusy } = useAction();

  const query = useQuery({ queryKey: qk.tasteTest(id), queryFn: () => getTasteTest(id), enabled: !!id });
  const test = query.data ?? null;

  useEffect(() => { void ensureTasteNotifications(); }, []);

  // Initialise the answer array from my saved answers (keeps in-progress edits).
  useEffect(() => {
    if (!test) return;
    const qn = test.questions.length;
    setAnswers((prev) => {
      if (prev.length === qn && prev.some((x) => x !== null)) return prev;
      const mine = test.answers.find((a) => a.voter === uid)?.answers;
      if (mine && mine.length === qn) return mine.map((v) => (typeof v === 'number' ? v : null));
      return Array.from({ length: qn }, () => null as number | null);
    });
  }, [test, uid]);

  const setAnswer = (i: number, v: number) => setAnswers((prev) => prev.map((a, idx) => (idx === i ? v : a)));

  const head = (
    <View style={styles.header}>
      <IconButton icon="chevron-back" bg onPress={() => router.back()} />
      <Text style={styles.headerTitle} numberOfLines={1}>{L.taste.title}</Text>
      <View style={{ width: 44 }} />
    </View>
  );

  // ---- guarded returns (after every hook) ----
  if (query.isLoading) {
    return <Screen pad={false}><View style={styles.body}>{head}<Spinner label={L.common.loading} /></View></Screen>;
  }
  if (query.isError || !test) {
    return (
      <Screen pad={false}>
        <View style={styles.body}>{head}<EmptyState icon="sad-outline" title={L.taste.loadError} action={L.common.back} onAction={() => router.back()} /></View>
      </Screen>
    );
  }

  const revealed = test.status === 'revealed';
  const hasAnswered = test.answers.some((a) => a.voter === uid);
  const answeredCount = answers.filter((a) => a !== null).length;
  const allAnswered = test.questions.length > 0 && answeredCount === test.questions.length;
  const showForm = !revealed && (!hasAnswered || editing);

  const submit = () => {
    if (!allAnswered) return;
    void runSubmit(() => submitTasteAnswers(id, answers as number[]), {
      onDone: (res) => {
        setEditing(false);
        queryClient.setQueryData(qk.tasteTest(id), res);
        if (activeId) void queryClient.invalidateQueries({ queryKey: qk.activeTasteTest(activeId) });
      },
    });
  };

  const reveal = () => {
    void runReveal(() => aiTasteResult(id), {
      onDone: (res) => {
        if (res?.test) queryClient.setQueryData(qk.tasteTest(id), res.test);
        if (activeId) void queryClient.invalidateQueries({ queryKey: qk.activeTasteTest(activeId) });
      },
    });
  };

  const addMissing = () => {
    if (!activeId || !test.result_recipe) return;
    void runAdd(() => addMissingFromRecipe(activeId, test.result_recipe!.id), {
      onDone: () => {
        success();
        setAddedMsg(L.taste.addedToList);
        void queryClient.invalidateQueries({ queryKey: qk.shopping(activeId) });
      },
    });
  };

  // ─── result ────────────────────────────────────────────────────────────────
  if (revealed) {
    const recipe = test.result_recipe;
    return (
      <Screen pad={false}>
        <View style={styles.body}>
          {head}
          <ScrollView showsVerticalScrollIndicator={false} contentContainerStyle={styles.scrollPad}>
            <Row gap={spacing.xs} style={{ marginBottom: spacing.sm, flexWrap: 'wrap' }}>
              <Pill icon="sparkles" label={L.taste.resultTitle} color={colors.accent} bg={withAlpha(colors.accent, 0.14)} />
              <Pill label={tasteSlotLabel[test.slot]} />
              <Pill label={L.taste.answeredBy(test.answers.length)} />
            </Row>

            {recipe ? (
              <>
                <View style={{ borderRadius: radius.lg, overflow: 'hidden' }}>
                  <RecipeImage recipe={recipe} height={220} rounded={false} />
                </View>
                <Title style={{ marginTop: spacing.md }}>{recipe.title}</Title>
                <Row gap={spacing.xs} style={{ marginTop: spacing.sm, flexWrap: 'wrap' }}>
                  <Pill icon="time-outline" label={`${recipe.time_total_min} min`} />
                  <Pill icon="people-outline" label={L.meals.servings(recipe.servings)} />
                  {recipe.kcal ? <Pill icon="flame-outline" label={L.meals.kcal(recipe.kcal)} /> : null}
                </Row>

                {test.result_reason ? (
                  <Card style={styles.whyCard}>
                    <SectionLabel style={{ marginBottom: 6 }}>{L.taste.whyThis}</SectionLabel>
                    <Text style={t.body}>{test.result_reason}</Text>
                  </Card>
                ) : null}

                {addedMsg ? (
                  <Row gap={spacing.xs} style={{ marginTop: spacing.md }}>
                    <Ionicons name="checkmark-circle" size={18} color={colors.herb} />
                    <Text style={[t.small, { color: colors.herb }]}>{addedMsg}</Text>
                  </Row>
                ) : null}

                <View style={styles.actions}>
                  <Button label={L.taste.cook} icon="restaurant-outline" onPress={() => router.push(`/cook/${recipe.id}`)} />
                  <Button label={L.taste.openRecipe} icon="book-outline" variant="secondary" onPress={() => router.push(`/meals/${recipe.id}`)} />
                  <Button label={L.taste.addMissing} icon="cart-outline" variant="secondary" loading={addBusy} onPress={addMissing} />
                  <Button label={L.taste.newRound} icon="refresh-outline" variant="ghost" onPress={() => router.replace('/taste')} />
                </View>
              </>
            ) : (
              <EmptyState icon="sad-outline" title={L.taste.noResult} action={L.taste.reveal} onAction={reveal} />
            )}
          </ScrollView>
        </View>
      </Screen>
    );
  }

  // ─── question form ───────────────────────────────────────────────────────────
  if (showForm) {
    return (
      <Screen pad={false}>
        <View style={styles.body}>
          {head}
          <ScrollView showsVerticalScrollIndicator={false} contentContainerStyle={styles.scrollPad}>
            <Muted style={{ marginBottom: spacing.md }}>{L.taste.progress(answeredCount, test.questions.length)}</Muted>
            {test.questions.map((q, i) => (
              <Card key={i} style={styles.qCard}>
                <Text style={[t.bodyStrong, { marginBottom: spacing.md }]}>{q.text}</Text>
                <LikertScale value={answers[i] ?? null} onChange={(v) => setAnswer(i, v)} />
              </Card>
            ))}
            <Button
              label={submitBusy ? L.taste.submitting : L.taste.submit}
              icon="checkmark-circle-outline"
              loading={submitBusy}
              disabled={!allAnswered}
              onPress={submit}
              style={{ marginTop: spacing.md }}
            />
            {editing ? (
              <Button label={L.common.cancel} variant="ghost" onPress={() => setEditing(false)} style={{ marginTop: spacing.sm }} />
            ) : null}
          </ScrollView>
        </View>
      </Screen>
    );
  }

  // ─── answered → wait / reveal ─────────────────────────────────────────────────
  return (
    <Screen pad={false}>
      <View style={styles.body}>
        {head}
        <ScrollView showsVerticalScrollIndicator={false} contentContainerStyle={styles.scrollPad}>
          <View style={styles.waitHero}>
            <View style={styles.waitIcon}>
              <Ionicons name="hourglass-outline" size={30} color={colors.accent} />
            </View>
            <Title style={{ textAlign: 'center', marginTop: spacing.md }}>{L.taste.waiting}</Title>
            <Muted style={{ textAlign: 'center', marginTop: 6 }}>{L.taste.answeredBy(test.answers.length)}</Muted>
          </View>

          {test.answers.length ? (
            <View style={styles.chips}>
              {test.answers.map((a) => (
                <View key={a.voter} style={styles.nameChip}>
                  <Avatar name={a.voter_name} size={22} />
                  <Text style={[t.small, { color: colors.text, marginLeft: 6 }]}>{a.voter_name}</Text>
                </View>
              ))}
            </View>
          ) : null}

          <View style={styles.actions}>
            <Button
              label={revealBusy ? L.taste.revealing : L.taste.reveal}
              icon="sparkles"
              loading={revealBusy}
              onPress={reveal}
            />
            <Button label={L.common.edit} variant="ghost" onPress={() => setEditing(true)} />
          </View>
        </ScrollView>
      </View>
    </Screen>
  );
}

const styles = StyleSheet.create({
  body: { flex: 1, paddingHorizontal: spacing.lg },
  header: { flexDirection: 'row', alignItems: 'center', paddingVertical: spacing.sm },
  headerTitle: { ...t.h2, flex: 1, textAlign: 'center' },
  scrollPad: { paddingBottom: spacing.huge },
  qCard: { marginBottom: spacing.md },
  whyCard: { marginTop: spacing.lg, borderColor: withAlpha(colors.accent, 0.35) },
  actions: { marginTop: spacing.xl, gap: spacing.sm },
  waitHero: { alignItems: 'center', marginTop: spacing.xl, marginBottom: spacing.lg },
  waitIcon: { width: 72, height: 72, borderRadius: 36, backgroundColor: withAlpha(colors.accent, 0.12), alignItems: 'center', justifyContent: 'center' },
  chips: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm, justifyContent: 'center' },
  nameChip: { flexDirection: 'row', alignItems: 'center', backgroundColor: colors.surfaceAlt, borderRadius: radius.pill, paddingVertical: 5, paddingHorizontal: 8, paddingRight: spacing.md },
});
