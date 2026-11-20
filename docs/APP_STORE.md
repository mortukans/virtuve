# Virtuve — App Store iesniegšanas komplekts

Viss, kas jāievada App Store Connect. Teksti ir latviešu valodā (lietotnes pamatvaloda),
App Review piezīmes — angliski (recenzentam). Rakstzīmju limiti ievēroti.

> **Pirms iesniegšanas:** nomaini `atbalsts@virtuve.lv` pret īstu pastkastīti, ko pārbaudi
> (vai izveido šo adresi). To izmanto gan atbalsta URL, gan privātuma politikā.

---

## 1. Lietotnes informācija (App Information)

| Lauks | Vērtība |
|---|---|
| **Nosaukums (Name)** | `Virtuve: ko ēdam?` |
| **Apakšvirsraksts (Subtitle)** | `Receptes no tā, kas ir mājās` |
| **Primārā kategorija** | Food & Drink (Ēdiens un dzērieni) |
| **Sekundārā kategorija** | Lifestyle |
| **Vecuma ierobežojums** | 4+ |
| **Primārā valoda** | Latviešu (Latvian) |
| **Bundle ID** | lv.virtuve.app |

Alternatīvi nosaukumi, ja “Virtuve: ko ēdam?” jau aizņemts: `Virtuve — ko ēdam?`, `Virtuve: receptes`.

---

## 2. Veikala lapa (katrai valodai — latviešu)

**Promo teksts (Promotional Text, ≤170):**
```
Nofotografē ledusskapi un uzzini, ko gatavot šovakar. 277+ receptes ar bildēm, ēdienu plāns un kopīgs pirkumu saraksts visai ģimenei.
```

**Atslēgvārdi (Keywords, ≤100, bez atstarpēm aiz komatiem):**
```
receptes,vakariņas,ēdiens,gatavošana,ledusskapis,pirkumu saraksts,ēdienkarte,ko ēdam,maltīte,plāns
```

**Apraksts (Description, ≤4000):**
```
Virtuve izdomā, ko gatavot no tā, kas tev JAU IR mājās — mazāk domāšanas, mazāk izmestas pārtikas un mazāk strīdu par vakariņām.

NOFOTOGRAFĒ LEDUSSKAPI
Uzņem bildi, un Virtuve atpazīst produktus un iesaka receptes tieši no tā, kas tev ir. Trūkstošās sastāvdaļas vari pievienot pirkumu sarakstam ar vienu pieskārienu.

KO ĒDAM ŠOVAKAR?
Pastāsti noskaņojumu un laiku, un saņem gatavas idejas. Katrai receptei — sastāvdaļas, soli pa solim pagatavošana, uzturvērtība un porciju rēķins.

277+ RECEPTES AR BILDĒM
Pārlūko lielu recepšu krātuvi pēc kategorijas (vista, gaļa, zivis, pasta, veģetāri, deserti un citas), meklē vai ļauj “Pārsteidz mani” izvēlēties tavā vietā.

PUSDIENU SPĒLE
Nevari izlemt? Švīkā receptes pa labi (garšo) vai pa kreisi (nē) kā randiņu lietotnē, apskati savas izvēles un izvēlies, ko gatavot.

VISAI MĀJSAIMNIECĪBAI
Kopīga virtuve, pirkumu saraksts un nedēļas plāns. Katram mājiniekam — savas preferences un alerģijas, ko Virtuve vienmēr ievēro. Balsojiet par vakariņām kopā.

GATAVOŠANAS REŽĪMS
Soli pa solim, ar taimeriem un padomu, ja kaut kas neizdodas.

Virtuve ir pilnībā latviešu valodā. Bez reklāmām. Bez izsekošanas.
```

---

## 3. URL-i

| Lauks | URL |
|---|---|
| **Privacy Policy URL** | `https://mortukans.github.io/virtuve/privacy.html` |
| **Support URL** | `https://mortukans.github.io/virtuve/` |
| **Marketing URL** (neobligāts) | `https://mortukans.github.io/virtuve/` |

> Šīs lapas ir šajā repo mapē `docs/` un tiek hostētas bez maksas ar GitHub Pages.
> Ja tev pieder domēns `virtuve.lv`, vēlāk vari pārcelt tās uz to.

---

## 4. App Review piezīmes (angliski — ievadi “App Review Information → Notes”)

```
Virtuve is a Latvian-only household cooking app for Latvia.

NO LOGIN REQUIRED TO REVIEW: the app signs in anonymously on first launch.
Complete the short onboarding (choose household size and a few preferences) to
create a household — then every feature works with no account.

Sign in with Apple is OPTIONAL (used only to sync across devices and add members).

How to test the core flow:
1. On the Home screen, tap the big "Ko ēdam šovakar?" card to generate recipe
   ideas, OR tap "Pusdienu spēle" (a swipe game) to browse meals.
2. Open any recipe and tap "Gatavot" for step-by-step cooking.
3. "Nofotografēt ledusskapi" uses the camera to recognize food and suggest
   recipes from what you have (optional).
4. "Pievienot trūkstošo pirkumiem" adds missing ingredients to the shopping list.

AI features (food recognition from photos, recipe generation) run on our server
and require a network connection.

Camera/Photos are used ONLY to photograph the fridge for food recognition, and
only when the user chooses.

Notifications are an OPTIONAL local daily reminder; no account or push is required.

ACCOUNT DELETION is available in-app: tab "Mēs" → "Dzēst kontu".

Contact for any review questions: atbalsts@virtuve.lv
```

**Sign-In info (App Review):** nav vajadzīgs demo konts — izmanto anonīmo pierakstīšanos.
Ja App Review tomēr prasa, atzīmē “Sign-in required: No”.

---

## 5. App Privacy (aizpildi ASC sadaļā “App Privacy”)

**Tracking:** No (neizsekojam lietotājus; nav reklāmas/analītikas SDK).

**Datu tipi, ko vācam** (visi: *Linked to the user*, mērķis *App Functionality*, *not used for tracking*):

| Kategorija | Konkrēti | Piezīme |
|---|---|---|
| Contact Info | Name | rādāmvārds |
| Contact Info | Email Address | tikai ja lietotājs izvēlas Sign in with Apple un dalās |
| Identifiers | User ID | anonīmais/Apple konta ID |
| User Content | Photos or Videos | ledusskapja/ēdiena foto |
| User Content | Other User Content | receptes, produkti, saraksts, preferences |
| Sensitive Info | — | alerģijas/uzturs (ar veselību saistīti) — deklarē šeit |

**Nevācam:** atrašanās vietu, kontaktus, pārlūkošanas vēsturi, reklāmas datus, lietošanas
analītiku vai diagnostiku (nav attiecīgu SDK).

**Trešās puses apstrādātāji** (minēti privātuma politikā): Supabase (glabāšana, ES), Anthropic/Claude
(AI apstrāde — netiek izmantota modeļu apmācībai), Apple (pierakstīšanās, neobligāti).

---

## 6. Ekrānuzņēmumi un video (shot list)

### Ekrānuzņēmumi — OBLIGĀTI (1–10 gab.)
Uzņem uz sava lielākā iPhone (Apple prasa 6.9"/6.7" izmēru). Vispirms ieej lietotnē, izveido
mājsaimniecību un pievieno pāris produktus, lai ekrāni izskatās “dzīvi”. Uz ierīces: **Sānu poga +
Skaļuma palielināšana**. (Vai iOS Simulatorā: Device → Screenshots.)

Ieteicamie 6 ekrāni (ar iespējamu virsrakstu uzrakstu):
1. **Sākums** — lielā “Ko ēdam šovakar?” kartīte + “Iesakām”. → *“Ko ēdam šovakar? Izlem sekundēs.”*
2. **Receptes iedvesmai** — foto režģis. → *“277+ receptes ar bildēm.”*
3. **Pusdienu spēle** — švīkājamā kartīte. → *“Švīkā un atrodi vakariņas.”*
4. **Receptes skats** — foto + sastāvdaļas + uzturvērtība. → *“Pilnas receptes ar uzturvērtību.”*
5. **Nofotografēt ledusskapi** — skenēšana/rezultāts. → *“Nofotografē ledusskapi, saņem idejas.”*
6. **Pirkumu saraksts / Plāns** — kopīgais saraksts. → *“Kopīgs pirkumu saraksts un plāns.”*

### App Preview video — NEOBLIGĀTS (15–30 s, vertikāls)
Ieraksti ar iOS ekrāna ierakstu (Vadības centrs). Ieteicamā plūsma:
Sākums → “Pusdienu spēle” → pāris švīki (vienu “garšo”) → apskati izvēles → atver recepti →
pievieno pirkumu sarakstam. Apgriez līdz ≤30 s, vertikāli. Skaņa nav obligāta.

> **Nav obligāts, lai iesniegtu** — Apple prasa tikai ekrānuzņēmumus. Video palīdz, bet nav bloķētājs.

---

## 7. Pirms “Submit for Review” — īss kontrolsaraksts
- [ ] Nomainīts `atbalsts@virtuve.lv` pret īstu pastkastīti (vai izveidota).
- [ ] Ievadīti Privacy / Support URL (4. un 3. sadaļa).
- [ ] Aizpildīta App Privacy pēc 5. sadaļas.
- [ ] Augšupielādēti ekrānuzņēmumi (6. sadaļa).
- [ ] Vecums 4+, kategorija Food & Drink.
- [ ] Eksporta atbilstība: lietotne jau deklarē `ITSAppUsesNonExemptEncryption = false` — atbildi “No” uz šifrēšanas jautājumu.
- [ ] Izvēlēts TestFlight būvējums (pašlaik 1.0 (10)) kā iesniedzamais.
