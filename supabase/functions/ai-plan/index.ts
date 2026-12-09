// Plan N dinners FROM THE RECIPE LIBRARY: the AI picks recipes that use what's at home and
// share ingredients across days (less shopping and waste). It never invents a recipe.
// Writes plan entries only for the requested empty days; returns the plan.
import { json, preflight } from '../_shared/cors.ts';
import { callClaude, extractJson, TEXT_MODEL } from '../_shared/claude.ts';
import { adminClient, HttpError, requireMember, requireUser } from '../_shared/supa.ts';
import { loadContext, renderContext } from '../_shared/context.ts';
import { candidateLines, loadLibrary, resolvePicks, shortlist } from '../_shared/library.ts';

const SYSTEM = `Tu palīdzi Latvijas mājsaimniecībai saplānot vakariņas vairākām dienām. Tev iedos numurētu recepšu sarakstu no mūsu recepšu krātuves.
Izvēlies receptes TIKAI no šī saraksta — neko neizdomā. Atbildi TIKAI ar JSON {"picks":[<numurs>, ...]} (secībā pa dienām), bez paskaidrojumiem.
Kā izvēlēties: pēc iespējas izmanto to, kas jau ir mājās ("mājās ir x/y"), vispirms produktus, kas drīz jāizlieto;
izvēlies receptes, kurām ir kopīgas sastāvdaļas, lai vienu nopirktu produktu izmanto vairākās dienās;
dažādība (ne divas zupas vai divi makaroni pēc kārtas); ievēro garšas un "negaršo".`;

/** Today's date in Latvia (the server runs in UTC: after midnight in Riga UTC is still "yesterday"). */
const rigaToday = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Riga' }).format(new Date());
const addDays = (iso: string, n: number) => { const d = new Date(`${iso}T12:00:00Z`); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
const ISO = /^\d{4}-\d{2}-\d{2}$/;

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return preflight();
  try {
    const uid = await requireUser(req);
    const body = await req.json() as { household: string; days?: number; dates?: string[] };
    const household = body.household;
    if (!household) throw new HttpError(400, 'no_household');
    const admin = adminClient();
    await requireMember(admin, household, uid);

    // Which days are already decided (a dish, "eating out" or "not cooking")? Those are never touched.
    const today = rigaToday();
    const horizon = addDays(today, 13);
    const { data: existing } = await admin.from('plan_entries').select('plan_date, recipe_id, status')
      .eq('household_id', household).gte('plan_date', today).lte('plan_date', horizon);
    const rows = (existing ?? []) as { plan_date: string; recipe_id: string | null; status: string }[];
    const taken = new Set(rows
      .filter((e) => e.recipe_id || e.status === 'eating_out' || e.status === 'not_cooking')
      .map((e) => e.plan_date));
    // Dishes already on the plan aren't picked again.
    const plannedIDs = new Set(rows.map((e) => e.recipe_id).filter((x): x is string => !!x));

    // Target dates: the ones the app asks for (native app), else the first N empty days from today (older app).
    let dates: string[];
    if (Array.isArray(body.dates) && body.dates.length) {
      dates = [...new Set(body.dates.filter((d) => typeof d === 'string' && ISO.test(d) && d >= today && d <= horizon))].sort();
    } else {
      const want = Math.max(1, Math.min(7, Math.round(Number(body.days) || 3)));
      dates = [];
      for (let i = 0; i < 14 && dates.length < want; i++) { const d = addDays(today, i); if (!taken.has(d)) dates.push(d); }
    }
    dates = dates.filter((d) => !taken.has(d)).slice(0, 7);
    if (dates.length === 0) return json({ entries: [] });
    const n = dates.length;

    const ctx = await loadContext(admin, household);
    const { data: eaterRows } = await admin.from('household_members').select('id, eats_by_default').eq('household_id', household);
    const whoEats = (eaterRows ?? []).filter((m: { eats_by_default: boolean }) => m.eats_by_default).map((m: { id: string }) => m.id);

    const library = await loadLibrary(admin, ctx);
    const cands = shortlist(library, ctx, { size: 70, exclude: plannedIDs });
    if (cands.length === 0) throw new HttpError(502, 'no_candidates');

    const prompt = [
      renderContext(ctx),
      '',
      `Izvēlies TIEŠI ${n} dažādas receptes (${n} numuri masīvā "picks").`,
      '',
      'Receptes, no kurām izvēlēties:',
      candidateLines(cands),
    ].join('\n');

    let picks: unknown = [];
    try {
      const raw = await callClaude({ model: TEXT_MODEL, system: SYSTEM, blocks: [{ type: 'text', text: prompt }], maxTokens: 400, effort: 'low' });
      picks = extractJson<{ picks?: unknown }>(raw).picks;
    } catch (e) { console.error('plan pick', e); }
    const chosen = resolvePicks(picks, cands, n);
    if (chosen.length === 0) throw new HttpError(502, 'ai_empty');

    // Only the target (empty) dates are written; decided days were filtered out above.
    const entries = chosen.map((c, i) => ({
      household_id: household, plan_date: dates[i],
      recipe_id: c.r.id, status: 'planned', who_eats: whoEats, note: null as string | null,
    }));
    const { error } = await admin.from('plan_entries').upsert(entries, { onConflict: 'household_id,plan_date' });
    if (error) { console.error('plan upsert', error); throw new HttpError(500, 'db_error'); }

    return json({
      entries: entries.map((e, i) => ({ ...e, recipe_title: chosen[i].r.title })),
      requested: n,
    });
  } catch (e) {
    const err = e instanceof HttpError ? e : new HttpError(500, 'error');
    return json({ error: err.code }, err.status);
  }
});
