// "Ko ēdam?" — pick 3 dinners FROM THE RECIPE LIBRARY that fit the household's inventory,
// preferences and tonight's mood. The AI only chooses; it never invents a recipe.
import { json, preflight } from '../_shared/cors.ts';
import { callClaude, extractJson, TEXT_MODEL } from '../_shared/claude.ts';
import { adminClient, HttpError, requireMember, requireUser } from '../_shared/supa.ts';
import { loadContext, renderContext } from '../_shared/context.ts';
import { candidateLines, loadLibrary, resolvePicks, shortlist } from '../_shared/library.ts';

const moodLine: Record<string, string> = {
  fast: 'Gribas ātri pagatavojamu ēdienu.',
  healthy: 'Gribas veselīgu ēdienu.',
  hungry: 'Esam ļoti izsalkuši — sātīgs ēdiens.',
  comfort: 'Gribas mājīgu, sātīgu "comfort food".',
  light: 'Gribas vieglu ēdienu.',
  use_soon: 'Obligāti izmanto produktus, kas drīz jāizlieto.',
  any: 'Nav īpašu vēlmju — izvēlies labāko.',
};
const effortLine: Record<string, string> = {
  minimal: 'Gandrīz nekāda darba — vienkāršas receptes ar maz sastāvdaļām.',
  normal: 'Normāls darba apjoms.',
  can_cook: 'Var arī pacensties — sarežģītāka recepte ir pieņemama.',
};

const SYSTEM = `Tu palīdzi Latvijas mājsaimniecībai izvēlēties vakariņas. Tev iedos numurētu recepšu sarakstu no mūsu recepšu krātuves.
Izvēlies TIEŠI 3 dažādas receptes TIKAI no šī saraksta — neko neizdomā.
Atbildi TIKAI ar JSON {"picks":[<numurs>,<numurs>,<numurs>]}, bez paskaidrojumiem.
Kā izvēlēties: pēc iespējas vairāk izmanto to, kas jau ir mājās ("mājās ir x/y"), īpaši produktus, kas drīz jāizlieto;
ievēro noskaņu, laiku, garšas un "negaršo"; trīs idejām jābūt atšķirīgām (piem., ne trīs zupas).`;

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return preflight();
  try {
    const uid = await requireUser(req);
    const { household, query } = await req.json() as { household: string; query: Record<string, unknown> };
    if (!household) throw new HttpError(400, 'no_household');
    const admin = adminClient();
    await requireMember(admin, household, uid);

    const eaters = Array.isArray(query?.eaters) ? query.eaters as string[] : [];
    const ctx = await loadContext(admin, household, eaters);
    const guests = Math.max(0, Math.min(20, Math.round(Number(query?.guests) || 0)));
    const eaterCount = ctx.eaterCount + guests;

    const mood = String(query?.mood ?? 'any');
    const effort = String(query?.effort ?? 'normal');
    const focus = typeof query?.focus === 'string' ? query.focus.trim().slice(0, 80) : '';
    const craving = typeof query?.craving === 'string' ? query.craving.trim().slice(0, 40) : '';
    const maxTime = Number(query?.max_time_min) || 0;
    const expiringFirst = Boolean(query?.prioritise_expiring) || mood === 'use_soon';

    const library = await loadLibrary(admin, ctx);
    const cands = shortlist(library, ctx, { size: 60, maxTime: maxTime || undefined, preferExpiring: expiringFirst });
    if (cands.length === 0) throw new HttpError(502, 'no_candidates');

    const lines = [
      moodLine[mood] ?? moodLine.any,
      effortLine[effort] ?? effortLine.normal,
      focus ? `OBLIGĀTI izvēlies receptes, kurās ir šis produkts: ${focus}.` : '',
      craving ? `Garšas noskaņa, ko gribas: ${craving}.` : '',
      maxTime ? `Maksimālais kopējais laiks: ${maxTime} minūtes.` : '',
      query?.cheap ? 'Lētais režīms: priekšroka receptēm, kurām gandrīz viss jau ir mājās.' : '',
      expiringFirst ? 'Prioritāte receptēm, kas izlieto produktus, kas drīz bojāsies.' : '',
      guests ? `Šovakar ir viesi — kopā ${eaterCount} ēdāji.` : '',
      '',
      renderContext(ctx),
      '',
      'Receptes, no kurām izvēlēties:',
      candidateLines(cands),
    ].join('\n');

    let picks: unknown = [];
    try {
      const raw = await callClaude({ model: TEXT_MODEL, system: SYSTEM, blocks: [{ type: 'text', text: lines }], maxTokens: 300, effort: 'low' });
      picks = extractJson<{ picks?: unknown }>(raw).picks;
    } catch (e) { console.error('pick', e); }
    const chosen = resolvePicks(picks, cands, 3);

    const ids = chosen.map((c) => c.r.id);
    const { data, error } = await admin.from('recipes').select('*').in('id', ids);
    if (error || !data) { console.error('load picks', error); throw new HttpError(500, 'db_error'); }
    const byId = new Map(data.map((r: { id: string }) => [r.id, r]));
    return json({ recipes: ids.map((id) => byId.get(id)).filter(Boolean) });
  } catch (e) {
    const err = e instanceof HttpError ? e : new HttpError(500, 'error');
    return json({ error: err.code }, err.status);
  }
});
