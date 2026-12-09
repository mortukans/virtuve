// The recipe library (household_id is null, with a photo) is the ONLY source of dinner
// suggestions: ideas, the week plan and the taste test all pick from it — the AI chooses,
// it never invents a recipe (invented ones have no photo).
import { type SupabaseClient } from 'npm:@supabase/supabase-js@2';
import { fold, type HouseholdContext, isSeasoning } from './context.ts';

export interface LibRecipe {
  id: string; title: string; summary: string; tags: string[];
  kcal: number | null; time_total_min: number;
  ingredients: { name: string }[];
}

/** Library entries that aren't a dinner (dessert, breakfast, side dish, drink …). */
const NOT_DINNER_CATS = new Set(['dessert', 'breakfast', 'side', 'drink', 'drinks', 'sauce', 'snack', 'baking']);
const NOT_DINNER_TAGS = new Set(['dessert', 'breakfast', 'drink', 'drinks', 'sauce', 'snack', 'side', 'baking', 'deserts', 'brokastis']);
const MEAT_CATS = new Set(['chicken', 'beef', 'pork', 'fish']);
const MEAT_TERMS = ['gaļ', 'vist', 'cāl', 'cūk', 'liellop', 'jēr', 'speķ', 'bekon', 'šķiņķ', 'desa', 'kotlet', 'frikadel', 'malt', 'zivs', 'zivj', 'lasi', 'tunz', 'garnel', 'vēž', 'siļķ'];
const ENCODED = /^(cat|p|c|f|src|lic|photo|photolic):/;

const catOf = (r: LibRecipe) => (r.tags ?? []).find((t) => t.startsWith('cat:'))?.slice(4) ?? '';
const names = (r: LibRecipe) => (Array.isArray(r.ingredients) ? r.ingredients : []).map((i) => String(i?.name ?? '')).filter(Boolean);

/** Photo library recipes that suit tonight's eaters: dinners only, allergies/"never" and diet respected. */
export async function loadLibrary(admin: SupabaseClient, ctx: HouseholdContext): Promise<LibRecipe[]> {
  const { data, error } = await admin.from('recipes')
    .select('id,title,summary,tags,kcal,time_total_min,ingredients')
    .is('household_id', null).not('image_url', 'is', null).limit(2000);
  if (error) console.error('library', error);
  const avoid = ctx.avoid.map(fold).filter((s) => s.length > 1);
  const veg = ctx.diet.some((d) => d === 'vegetarian' || d === 'vegan');
  return ((data ?? []) as LibRecipe[]).filter((r) => {
    const tags = (r.tags ?? []).map((t) => t.toLowerCase());
    if (NOT_DINNER_CATS.has(catOf(r)) || tags.some((t) => NOT_DINNER_TAGS.has(t))) return false;
    const hay = [r.title, ...tags, ...names(r)].map(fold);
    if (avoid.some((b) => hay.some((h) => h.includes(b)))) return false;
    if (veg && !tags.includes('vegetarian') && !tags.includes('vegan')) {
      if (MEAT_CATS.has(catOf(r))) return false;
      const t = r.title.toLowerCase();
      if (MEAT_TERMS.some((m) => t.includes(m))) return false;
    }
    return true;
  });
}

export interface Fit { have: number; total: number; expiring: string[] }

/** How well a recipe uses what's at home (main ingredients only; seasonings don't count). */
export function fitOf(r: LibRecipe, ctx: HouseholdContext): Fit {
  const main = ctx.items.filter((i) => !isSeasoning(i.name, i.category)).map((i) => ({ n: fold(i.name), i }));
  const ings = names(r).filter((n) => !isSeasoning(n)).map(fold);
  let have = 0; const expiring = new Set<string>();
  for (const ing of ings) {
    const hit = main.find(({ n }) => n.length > 2 && ing.length > 2 && (ing.includes(n) || n.includes(ing)));
    if (!hit) continue;
    have += 1;
    if (['use_today', 'use_soon', 'expired'].includes(hit.i.freshness)) expiring.add(hit.i.name);
  }
  return { have, total: ings.length, expiring: [...expiring] };
}

export interface Cand { r: LibRecipe; fit: Fit }

/**
 * A bounded, varied shortlist for the model: the best inventory matches plus a random
 * spread of the rest (so it isn't the same 3 every night), minus recently cooked titles
 * and `exclude` ids. `maxTime` is a soft filter (dropped if it leaves too few).
 */
export function shortlist(all: LibRecipe[], ctx: HouseholdContext, opts: { size?: number; maxTime?: number; exclude?: Set<string>; preferExpiring?: boolean } = {}): Cand[] {
  const size = opts.size ?? 60;
  const recent = new Set(ctx.recentTitles.map(fold));
  let pool = all.filter((r) => !opts.exclude?.has(r.id) && !recent.has(fold(r.title)));
  if (opts.maxTime) {
    const quick = pool.filter((r) => r.time_total_min <= opts.maxTime! + 10);
    if (quick.length >= 6) pool = quick;
  }
  const scored = pool.map((r) => {
    const fit = fitOf(r, ctx);
    const score = fit.have * 2 + fit.expiring.length * (opts.preferExpiring ? 6 : 3) + Math.random() * 3;
    return { r, fit, score };
  }).sort((a, b) => b.score - a.score);
  const top = scored.slice(0, Math.ceil(size * 0.6));
  const rest = scored.slice(top.length);
  for (let i = rest.length - 1; i > 0; i -= 1) { const j = Math.floor(Math.random() * (i + 1)); [rest[i], rest[j]] = [rest[j], rest[i]]; }
  const list = [...top, ...rest.slice(0, size - top.length)];
  for (let i = list.length - 1; i > 0; i -= 1) { const j = Math.floor(Math.random() * (i + 1)); [list[i], list[j]] = [list[j], list[i]]; }
  return list.map(({ r, fit }) => ({ r, fit }));
}

/** Numbered candidate lines for the prompt (1-based). */
export function candidateLines(cands: Cand[]): string {
  return cands.map(({ r, fit }, i) => {
    const vis = (r.tags ?? []).filter((t) => !ENCODED.test(t)).slice(0, 4).join(', ');
    const main = names(r).filter((n) => !isSeasoning(n)).slice(0, 6).join(', ');
    return `${i + 1}. ${r.title}${vis ? ` [${vis}]` : ''} · ${r.time_total_min} min` +
      ` · mājās ir ${fit.have}/${fit.total}` +
      (fit.expiring.length ? ` · izlieto: ${fit.expiring.join(', ')}` : '') +
      (main ? ` · sastāvdaļas: ${main}` : '');
  }).join('\n');
}

/** Parse the model's 1-based picks → distinct candidates; top up from the best-fitting rest. */
export function resolvePicks(raw: unknown, cands: Cand[], n: number): Cand[] {
  const out: Cand[] = []; const seen = new Set<string>();
  for (const p of Array.isArray(raw) ? raw : []) {
    const c = cands[Math.round(Number(p)) - 1];
    if (c && !seen.has(c.r.id)) { out.push(c); seen.add(c.r.id); }
    if (out.length >= n) return out;
  }
  const backup = [...cands].sort((a, b) => (b.fit.have + b.fit.expiring.length * 2) - (a.fit.have + a.fit.expiring.length * 2));
  for (const c of backup) {
    if (out.length >= n) break;
    if (!seen.has(c.r.id)) { out.push(c); seen.add(c.r.id); }
  }
  return out;
}
