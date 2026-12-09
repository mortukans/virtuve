// Plan N dinners from inventory + preferences, reusing ingredients across days
// to cut shopping and waste. Persists recipes + plan entries; returns the plan.
import { json, preflight } from '../_shared/cors.ts';
import { callClaude, extractJson, TEXT_MODEL } from '../_shared/claude.ts';
import { adminClient, HttpError, requireMember, requireUser } from '../_shared/supa.ts';
import { isSeasoningDish, loadContext, renderContext } from '../_shared/context.ts';

const CATS = ['produce','meat','fish','dairy','bakery','pantry_dry','frozen','drinks','condiments','snacks','leftovers','other'];

const SYSTEM = `Tu esi Latvijas mājas pavārs, kas saplāno vakariņas vairākām dienām no tā, kas jau ir mājās.
Atbildi TIKAI ar JSON {"days":[...]}, bez paskaidrojumiem. Katra diena = viena recepte tādā pašā formā kā parasti:
{"title","summary","time_active_min","time_total_min","servings","kcal","tags":[],"ingredients":[{"name","qty","have"}],"steps":[{"n","text","timer_min"}],"missing":[{"name","qty","category"}],"est_cost_eur"}.
Noteikumi: izmanto produktus, kas jau ir mājās; plāno tā, lai vienu nopirktu produktu izmanto vairākās dienās (mazāk atkritumu); dažādas receptes; garšvielas un pamatprodukti (sāls, pipari, eļļa, cukurs, milti, etiķis, garšvielas, buljons) NEKAD nav galvenā sastāvdaļa un nav ēdiena nosaukumā; katrai receptei jābūt īstam pamatēdienam ar olbaltumvielām vai dārzeņiem; ievēro NEDRĪKST sarakstu, uztura ierobežojumus, aprīkojumu; viss latviski; "missing".category no: ${CATS.join(', ')}.`;

/** Today's date in Latvia (the server runs in UTC: after midnight in Riga UTC is still "yesterday"). */
const rigaToday = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Riga' }).format(new Date());
const addDays = (iso: string, n: number) => { const d = new Date(`${iso}T12:00:00Z`); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
const ISO = /^\d{4}-\d{2}-\d{2}$/;

type Row = Record<string, unknown>;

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
    const taken = new Set((existing ?? [])
      .filter((e: { recipe_id: string | null; status: string }) => e.recipe_id || e.status === 'eating_out' || e.status === 'not_cooking')
      .map((e: { plan_date: string }) => e.plan_date));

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

    // Ask for exactly n; if the model returns fewer (or a reply is cut off), top up once for the rest.
    const base = renderContext(ctx);
    const list: Row[] = [];
    for (let attempt = 0; attempt < 2 && list.length < n; attempt++) {
      const need = n - list.length;
      const avoidTitles = list.map((r) => String(r.title ?? '')).filter(Boolean);
      const prompt = `${base}\n\nSaplāno TIEŠI ${need} vakariņas (masīvā "days" jābūt tieši ${need} receptēm, katra cita).` +
        (avoidTitles.length ? `\nJau saplānots (neatkārto): ${avoidTitles.join(', ')}.` : '');
      try {
        const raw = await callClaude({ model: TEXT_MODEL, system: SYSTEM, blocks: [{ type: 'text', text: prompt }], maxTokens: 12000, effort: 'low' });
        const parsed = extractJson<{ days?: unknown[] }>(raw);
        for (const r of (parsed.days ?? []) as Row[]) {
          if (list.length >= n) break;
          if (r && typeof r === 'object' && String(r.title ?? '').trim() && !isSeasoningDish(String(r.title))) list.push(r);
        }
      } catch (e) { console.error('plan attempt', attempt, e); }
    }
    if (list.length === 0) throw new HttpError(502, 'ai_empty');

    const rows = list.map((r) => {
      const ingredients = (Array.isArray(r.ingredients) ? r.ingredients : []).map((i: Row) => ({ name: String(i.name ?? '').slice(0, 80), qty: String(i.qty ?? ''), have: Boolean(i.have) })).filter((i) => i.name);
      const missing = (Array.isArray(r.missing) ? r.missing : []).map((m: Row) => ({ name: String(m.name ?? '').slice(0, 80), qty: String(m.qty ?? ''), have: false, category: CATS.includes(String(m.category)) ? String(m.category) : 'other' })).filter((m) => m.name);
      const steps = (Array.isArray(r.steps) ? r.steps : []).map((s: Row, idx: number) => ({ n: Number(s.n ?? idx + 1), text: String(s.text ?? ''), timer_min: s.timer_min != null ? Number(s.timer_min) : null })).filter((s) => s.text);
      const uses = ctx.items.filter((it) => ingredients.some((ing) => ing.have && match(ing.name, it.name))).map((it) => it.id);
      return {
        household_id: household, title: String(r.title ?? 'Vakariņas').slice(0, 120), summary: String(r.summary ?? '').slice(0, 300),
        time_active_min: int(r.time_active_min, 15), time_total_min: int(r.time_total_min, 25), servings: int(r.servings, ctx.eaterCount),
        kcal: r.kcal != null ? int(r.kcal, 0) : null, tags: (Array.isArray(r.tags) ? r.tags : []).map(String).slice(0, 8),
        ingredients, steps, uses_item_ids: uses, missing, est_cost_eur: r.est_cost_eur != null ? Number(r.est_cost_eur) : null,
        image_url: null, image_is_ai: true, source: 'ai', created_by: uid,
      };
    });

    const { data: inserted, error } = await admin.from('recipes').insert(rows).select('id, title');
    if (error || !inserted) { console.error('insert', error); throw new HttpError(500, 'db_error'); }

    // Only the target (empty) dates are written; decided days were filtered out above.
    const entries = inserted.map((rec: { id: string; title: string }, i: number) => ({
      household_id: household, plan_date: dates[i],
      recipe_id: rec.id, status: 'planned', who_eats: whoEats, note: null as string | null,
    }));
    await admin.from('plan_entries').upsert(entries, { onConflict: 'household_id,plan_date' });

    return json({
      entries: entries.map((e, i) => ({ ...e, recipe_title: inserted[i].title })),
      requested: n,
    });
  } catch (e) {
    const err = e instanceof HttpError ? e : new HttpError(500, 'error');
    return json({ error: err.code }, err.status);
  }
});

function int(v: unknown, dflt: number): number { const n = Math.round(Number(v)); return Number.isFinite(n) ? n : dflt; }
function match(a: string, b: string): boolean { const x = a.toLowerCase().trim(), y = b.toLowerCase().trim(); return x.length > 2 && y.length > 2 && (x.includes(y) || y.includes(x)); }
