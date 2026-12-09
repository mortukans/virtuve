// "Garšas tests" result — read everyone's answers to a test and pick the single
// best-matching meal from the recipe library, with a one-line Latvian reason.
import { json, preflight } from '../_shared/cors.ts';
import { callClaude, extractJson, TEXT_MODEL } from '../_shared/claude.ts';
import { adminClient, HttpError, requireMember, requireUser, userClient } from '../_shared/supa.ts';
import { loadContext } from '../_shared/context.ts';
import { candidateLines, loadLibrary, shortlist } from '../_shared/library.ts';

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return preflight();
  try {
    const uid = await requireUser(req);
    const { test } = await req.json() as { test: string };
    if (!test) throw new HttpError(400, 'no_test');
    const admin = adminClient();

    const { data: t } = await admin.from('taste_tests').select('*').eq('id', test).single();
    if (!t) throw new HttpError(404, 'not_found');
    await requireMember(admin, t.household_id, uid);

    const { data: answerRows } = await admin.from('taste_answers').select('answers').eq('test_id', test);
    const answers = (answerRows ?? []).map((a: { answers: unknown }) => (Array.isArray(a.answers) ? a.answers as unknown[] : []));
    if (answers.length === 0) throw new HttpError(400, 'no_answers');

    const questions = (t.questions ?? []) as { text: string }[];
    // Average lean per question across everyone who answered (−2..+2).
    const leans = questions.map((_q, i) => {
      const vals = answers.map((a) => Number(a[i])).filter((v) => Number.isFinite(v));
      const avg = vals.length ? vals.reduce((s, v) => s + v, 0) / vals.length : 0;
      return Math.max(-2, Math.min(2, avg));
    });

    // Candidates = the photo recipe library only (dinners, allergies/diet respected).
    const ctx = await loadContext(admin, t.household_id);
    const cands = shortlist(await loadLibrary(admin, ctx), ctx, { size: 70 });
    if (cands.length === 0) throw new HttpError(502, 'no_candidates');

    const qLines = questions.map((q, i) => `- "${q.text}" → ${leans[i] >= 0 ? '+' : ''}${leans[i].toFixed(1)}`).join('\n');
    const cLines = candidateLines(cands);

    const SYSTEM = `Tu izvēlies VIENU vakariņu ieteikumu mājsaimniecībai, balstoties uz viņu "garšas testa" atbildēm.
Atbildi TIKAI ar JSON {"pick": <numurs no saraksta>, "reason":"<īss pamatojums latviski, 1 teikums>"}.
Izvēlies recepti TIKAI no saraksta (neko neizdomā), kas vislabāk atbilst kopējai noskaņai. Pamatojumā paskaidro, kāpēc tieši šī sakrīt ar to, ko viņi vēlas.`;
    const prompt = [
      `Jautājumi un mājsaimniecības kopējā nosliece (−2 = noteikti nē … +2 = noteikti jā), ${answers.length} atbildētāji:`,
      qLines, '',
      'Receptes, no kurām izvēlēties (izvēlies vienu numuru):',
      cLines,
    ].join('\n');

    const raw = await callClaude({ model: TEXT_MODEL, system: SYSTEM, blocks: [{ type: 'text', text: prompt }], maxTokens: 500, effort: 'medium' });
    const parsed = extractJson<{ pick?: unknown; reason?: unknown }>(raw);
    let idx = Math.round(Number(parsed.pick)) - 1;
    if (!Number.isInteger(idx) || idx < 0 || idx >= cands.length) idx = 0;
    const reason = String(parsed.reason ?? '').trim().slice(0, 240) || null;

    const { error: uErr } = await admin.from('taste_tests')
      .update({ result_recipe_id: cands[idx].r.id, result_reason: reason, status: 'revealed', revealed_at: new Date().toISOString() })
      .eq('id', test);
    if (uErr) { console.error('update taste_test', uErr); throw new HttpError(500, 'db_error'); }

    const { data: full, error: tErr } = await userClient(req).rpc('get_taste_test', { p_test: test });
    if (tErr) { console.error('get_taste_test', tErr); throw new HttpError(500, 'db_error'); }
    return json({ test: full });
  } catch (e) {
    const err = e instanceof HttpError ? e : new HttpError(500, 'error');
    return json({ error: err.code }, err.status);
  }
});
