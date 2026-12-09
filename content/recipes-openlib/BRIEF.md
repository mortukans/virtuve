# Open-licence recipe import — brief

Goal: add **150 high-quality recipes** to Virtuve's global library (Latvian-only household dinner app,
iOS). Source: the **Wikibooks Cookbook** (CC BY-SA 4.0). Each recipe is translated and adapted for
Latvia and for every app feature, keeping attribution. The current library (277 recipes, titles in
`source/existing_titles.txt`) stays; avoid near-duplicates of those titles.

## Files

- `source/pages.json` — 1,592 Wikibooks pages: `{pageid, title, revid, text (wikitext), cats, course}`.
- `source/candidates.json` — 1,413 pre-filtered complete recipes: `{id (=pageid), title, course, ni (#ingredients),
  ns (#steps), img, nutr, time, cats}`.
- `selection.json` — the chosen 150 (written by the selection step).
- `recipes/<pageid>.json` — one adapted recipe per file (written by the adaptation step).

## Licence rules (CC BY-SA 4.0)

- Adapted recipes are derivative works: keep `source` (title, url, revid, licence) and a Latvian
  `changes` line. They will be shown in the app as "Pēc Wikibooks receptes (CC BY-SA 4.0), pielāgota".
- Only use the recipe's own page text. Photos are handled separately (real Wikimedia Commons photos).

## Adapted recipe JSON (exact shape)

```json
{
  "pageid": 127881,
  "title": "Liellopa stroganovs ar olu nūdelēm",
  "summary": "Krēmīga sēņu un liellopa mērce ar nūdelēm — vakariņas 30 minūtēs.",
  "category": "beef",
  "servings": 4,
  "time_active_min": 20,
  "time_total_min": 30,
  "kcal": 520, "protein_g": 32, "carbs_g": 45, "fat_g": 22,
  "tags": ["fast", "comfort", "one_pan"],
  "est_cost_eur": 9.5,
  "ingredients": [
    {"name": "Liellopa gaļa", "qty": "500 g", "category": "meat"},
    {"name": "Šampinjoni", "qty": "250 g", "category": "produce"},
    {"name": "Sāls", "qty": "pēc garšas", "category": "condiments"}
  ],
  "steps": [
    {"n": 1, "text": "Nūdeles vāri sālītā ūdenī pēc iepakojuma norādēm, nokāš.", "timer_min": 8},
    {"n": 2, "text": "…", "timer_min": null}
  ],
  "photo_query": "beef stroganoff",
  "source": {"title": "Cookbook:20-Minute Beef Stroganoff",
             "url": "https://en.wikibooks.org/wiki/Cookbook:20-Minute_Beef_Stroganoff",
             "revid": 4300000, "license": "CC BY-SA 4.0"},
  "changes": "Tulkota latviski, pārrēķināta metriskajās mērvienībās, gatavo zupu konservu aizstāj krējums un buljons."
}
```

Field rules:
- `category` (app discovery filter, exactly one): `chicken` · `beef` (any red meat incl. lamb/mince) ·
  `pork` · `fish` (fish & seafood) · `pasta` · `vegetarian` · `breakfast` · `dessert` · `side`
  (side dishes, salads that are sides, sauces-with-a-dish). Soups go by main ingredient (a vegetable
  soup = `vegetarian`, chicken soup = `chicken`).
- `tags` (0–5, only from): `fast` (≤ 30 min total), `healthy`, `cheap`, `high_protein`, `comfort`,
  `light`, `vegetarian`, `vegan`, `kids`, `one_pan`, `oven`, `air_fryer`, `spicy`, `gluten_free`,
  `soup`, `salad`, `make_ahead`.
- Numbers: per-portion `kcal` + macros (use the page's Nutrition Summary when present, else estimate
  honestly); `est_cost_eur` = whole recipe at Latvian supermarket prices (Rimi/Maxima, 2026).
- `ingredients`: Latvian product names as a shopper would write them (singular/plural as on a shopping
  list: "Olas", "Sīpols", "Vistas fileja", "Krējums 20%"), so "what's at home" matching works.
  Metric quantities, sensibly rounded (g, kg, ml, l, gab., ēd.k., tēj.k., šķipsna, pēc garšas).
  `category` from: produce, meat, fish, dairy, bakery, pantry_dry, frozen, drinks, condiments, snacks, other.
  Replace US convenience products (cream-of-X soup, cake mix, Velveeta, cups of shortening…) with
  ordinary ingredients available in Latvia, and say so in `changes`.
- `steps`: 5–10 clear Latvian imperative steps, one main action each, in cooking order. Put every
  waiting/cooking time in `timer_min` (integer minutes) — cook mode turns them into timers. Include
  temperatures in °C. No step numbers inside `text`.
- NO AI images. `photo_query` (English): the plain dish name to search Wikimedia Commons for a real,
  freely licensed photo of the finished dish (e.g. "beef stroganoff", "shakshuka", "kugelis").
- `title`/`summary`: natural Latvian, correct diacritics, no exclamation spam. Keep the dish
  recognisable (e.g. "Šakšuka", "Minestrone zupa", "Cāļa karijs").
- Use the exact `source.url` form `https://en.wikibooks.org/wiki/` + title with spaces → underscores.
- If a source recipe turns out unusable (broken, unsafe, absurd), skip it and use one of the reserves
  in `selection.json`; report it.

Validate each file parses as JSON. Write UTF-8 without BOM.
