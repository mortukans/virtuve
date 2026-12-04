// "Garšas tests" — generate N varied Latvian agree/disagree mood statements for a
// household meal decision, create the test, and return it. Holds the key server-side.
import { json, preflight } from '../_shared/cors.ts';
import { callClaude, extractJson, TEXT_MODEL } from '../_shared/claude.ts';
import { adminClient, HttpError, requireMember, requireUser, userClient } from '../_shared/supa.ts';
import { loadContext, renderContext } from '../_shared/context.ts';

const SYSTEM = `Tu veido jautrus "garšas testa" jautājumus mājsaimniecībai, lai palīdzētu izlemt, ko ēst.
Atbildi TIKAI ar JSON {"questions":[{"text":"<latviski>","axis":"<tēma>"}]} — bez paskaidrojumiem, bez koda blokiem.
Katrs jautājums ir APGALVOJUMS, uz ko atbild skalā no "noteikti nē" līdz "noteikti jā"
(piem. "Šovakar gribas kaut ko siltu un mājīgu" vai "Būtu prieks pamēģināt kaut ko jaunu").
Noteikumi:
- Dažādas tēmas (axis): noskaņa, izsalkums, siltums, vieglums, ātrums, darbs/sātīgums, pikantums, svaigums, saldums, piedzīvojums (jauns vai pazīstams), virtuve (itāļu/aziātu/latviešu), tekstūra.
- Īsi, konkrēti, sarunvalodā. Jautā par NOSKAŅU un vēlmēm, NE par konkrētu recepti vai produktu.
- Visi teksti latviešu valodā. Nejautā par alerģijām.`;

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return preflight();
  try {
    const uid = await requireUser(req);
    const { household, slot, num_questions } = await req.json() as { household: string; slot?: string; num_questions?: number };
    if (!household) throw new HttpError(400, 'no_household');
    const admin = adminClient();
    await requireMember(admin, household, uid);

    const n = Math.max(5, Math.min(20, Math.round(Number(num_questions) || 8)));
    const theSlot = slot === 'tomorrow' ? 'tomorrow' : 'tonight';

    // Recent questions, to avoid repeating the same ones day to day.
    const { data: recent } = await admin.from('taste_tests')
      .select('questions').eq('household_id', household).order('created_at', { ascending: false }).limit(6);
    const recentTexts = (recent ?? [])
      .flatMap((r: { questions?: { text?: string }[] }) => (r.questions ?? []).map((q) => q?.text))
      .filter(Boolean).slice(0, 60);

    const ctx = await loadContext(admin, household);
    const when = theSlot === 'tomorrow' ? 'rītdienas ēdienam' : 'šī vakara ēdienam';
    const prompt = [
      `Izveido TIEŠI ${n} jautājumus ${when}.`,
      recentTexts.length ? `NEATKĀRTO šos nesen jau uzdotos jautājumus:\n- ${recentTexts.join('\n- ')}` : '',
      '',
      'Mazliet ņem vērā kontekstu (bet jautā par noskaņu, ne konkrētiem produktiem):',
      renderContext(ctx),
    ].filter(Boolean).join('\n');

    const raw = await callClaude({ model: TEXT_MODEL, system: SYSTEM, blocks: [{ type: 'text', text: prompt }], maxTokens: 2000, effort: 'low' });
    const parsed = extractJson<{ questions?: { text?: unknown; axis?: unknown }[] }>(raw);
    const questions = (parsed.questions ?? [])
      .map((q) => ({ text: String(q?.text ?? '').trim().slice(0, 160), axis: String(q?.axis ?? '').trim().slice(0, 24) || null }))
      .filter((q) => q.text.length > 2)
      .slice(0, n);
    if (questions.length < 3) throw new HttpError(502, 'ai_empty');

    const { data, error } = await admin.from('taste_tests')
      .insert({ household_id: household, created_by: uid, slot: theSlot, num_questions: questions.length, questions })
      .select('id').single();
    if (error || !data) { console.error('insert taste_test', error); throw new HttpError(500, 'db_error'); }

    // Return the authoritative test built by the SQL helper, as the calling user.
    const { data: test, error: tErr } = await userClient(req).rpc('get_taste_test', { p_test: data.id });
    if (tErr) { console.error('get_taste_test', tErr); throw new HttpError(500, 'db_error'); }
    return json({ test });
  } catch (e) {
    const err = e instanceof HttpError ? e : new HttpError(500, 'error');
    return json({ error: err.code }, err.status);
  }
});
