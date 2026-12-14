# 05 · Animation checklist

Use this list to check that every animation in 04-Motion.md is built and working. Go through it on a **real iPhone**, not only the Simulator, then tick each box. Anything that fails goes back as a bug with its ID (for example `A-07`, `S-12a-3`).

- **Source of truth:** 04-Motion.md (what moves and when), `SwiftUI/DesignSystem/Motion.swift` (exact values), and the canvas. The canvas has live demos on the **Dizaina sistēma un kustības** board, and five clickable prototypes: 01a Šovakar, 03a Balsojums, 05d Līmenis pabeigts, 08a Pirkumi and 12a Švīko.
- **Rule of thumb:** if a screen looks the same on frame 1 as on frame 30, its entrance is missing.

---

## How to test

1. **Slow it down.** In the Simulator, turn on Debug → Slow Animations. Entrances should clearly bounce (overshoot, then settle), not slide or fade flat.
2. **Record the screen** on a device (Control Center → Screen Recording) and step through it frame by frame. This is how build 1 was reviewed.
3. **Turn on Reduce Motion** (Settings → Accessibility → Motion) and go through section D.
4. **Check for hitches** with Instruments → Animation Hitches on the oldest supported iPhone. There should be no red hitches during entrances, swipes or confetti.
5. **Open every screen two ways:**
   - first time, and on a second visit (tab switch and back);
   - by push, and from a deep link or notification.

   Entrances must play every time a screen appears, and must **not** replay while the user scrolls.

---

## A. Motion kit and global rules

- [ ] **A-01** The app uses `Motion.swift` exactly as shipped: `Motion.standard`, `rise`, `pop`, `deal`, `fill`, `stagger = 0.06`. There are no hand-tuned copies with other values (search the project for `.spring(` and `.easeInOut(`).
- [ ] **A-02** `riseIn(index)` is on every card, row, section and button that appears. Each list passes **its own index** (0, 1, 2…), so items land one after another 60 ms apart, not all at once.
- [ ] **A-03** `riseIn` / `popIn` / `dealIn` sit on the view itself, not on a parent container. A modifier on the whole `ScrollView` animates the screen as one block. That is wrong.
- [ ] **A-04** No blank frames. The content view is in the hierarchy from the **first frame** of the push or sheet, so its entrance runs **during** the transition.
  - Data still loading: show skeleton rows with their own `riseIn`. Never show an empty page.
  - Build 1 had 0.3–0.5 s of empty screen on cook mode, the finish screen, Idejas, Settings, Mēs and the plan list (fix list #12, #26).
- [ ] **A-05** Entrances in `LazyVStack` / `List` don't replay when rows scroll back into view. Only rows on screen at appear time animate. Rows below the fold appear without delay, or with index 0.
- [ ] **A-06** Every tappable sticker (button, chip, tile, segment, vote button, mode card) uses `VButtonStyle` or `ChunkyPressStyle`: it sinks 4–5 pt into its shadow, and the shadow shrinks to 1 pt while pressed.
- [ ] **A-07** That press works on **every** tappable sticker, including cards that use `onTapGesture`. Convert those to `Button` + `ChunkyPressStyle`.
- [ ] **A-08** Every counter uses `.rollingNumber()` (`contentTransition(.numericText())`) and changes inside `withAnimation`, so digits roll instead of jumping. This includes "2/3", "1 no 7", guest steppers, "Izvēlēti n no 3", shopping counters, portions and quiz counts.
- [ ] **A-09** Progress bars and rings fill with `Motion.fill` from their old value to the new one. They never snap.
- [ ] **A-10** Loops (`wiggle`, `pulseRing`, `bob`, `breathe`): at most **2** on screen at once. If two items both wiggle, they run with offset phases, so they don't move in sync.
- [ ] **A-11** Loops stop when their view leaves the screen. They also stop when the app is in the background (no CPU use in Instruments while idle on another tab).
- [ ] **A-12** No animation blocks input. The user can tap a button while it is still rising in. Nothing waits for an animation to finish, and every animation is under 0.7 s.
- [ ] **A-13** Confetti (`ConfettiView`) sits on top in a `ZStack`, has `.allowsHitTesting(false)` and gets a fresh `.id(…)` each time it fires, so it plays again on the next win.
- [ ] **A-14** Sheets use `presentationCornerRadius(28)`. Cook mode and celebration screens use `.fullScreenCover`, and their main card deals in.
- [ ] **A-15** The floating `GameTabBar`:
  - the selected tab's pill moves between tabs with `Motion.pop` (`matchedGeometryEffect`);
  - the icon pops;
  - every tab change gives a `.selection` haptic.
- [ ] **A-16** Toasts slide up from the bottom with `riseIn`, their icon pops, and they slide down after 4 s. They sit **above** the bottom action bar and tab bar, never on top of a button (fix list #4).

---

## B. Per screen

Each line is one thing to see. Open the screen, watch, tap, tick.

### 00 Onboarding
- [ ] **S-00a-1** Sveiki: the food stickers deal in from both sides, the app mark pops in, and the title and lines rise in (index 6–8).
- [ ] **S-00a-2** Sveiki: the mark bobs, light confetti plays (14 bits), and "Sākt" breathes.
- [ ] **S-00b-1** Steps b–d: the title and sections rise in.
- [ ] **S-00b-2** A chip toggle pops and gives a `.selection` haptic. A new "Neēdam" tag pops in.
- [ ] **S-00c-1** Svarīgākais: tiles 1–7 rise in one by one.
- [ ] **S-00c-2** Selecting a tile fills it with colour, and its ✓ badge pops in.
- [ ] **S-00c-3** A 4th selection makes the tile shake (±6 pt × 3) and gives a `.warning` haptic.
- [ ] **S-00d-1** "Sākt spēli!" → full confetti and a `.success` haptic on the first Šovakar load. It plays once only, never on later launches.
- [ ] **S-00e-1** Pievienoties: the code boxes pop in one by one, and each typed character pops its box.
- [ ] **S-00e-2** A wrong code shakes the whole row and gives an `.error` haptic.
- [ ] **S-00-3** The Mēs empty state never flashes behind onboarding (fix list #23).

### 01 Šovakar
- [ ] **S-01a-1** The header fades in, and cards 1–5 rise in one by one.
- [ ] **S-01a-2** The food photos on "Ātrās idejas" deal in.
- [ ] **S-01a-3** Crew avatars: a tap pops the ✓ badge in or out, and an unselected avatar desaturates.
- [ ] **S-01a-4** The week path's **today** node has `pulseRing`, and the mode stickers wiggle (offset phases).
- [ ] **S-01b-1** Live vote: the cards rise in, "Balsot" has `pulseRing`, and the vote sticker wiggles.
- [ ] **S-01c-1** Decided: the dish card deals in. The "IZLEMTS!" stamp slams in (scale 2.2 → 1, −6°), and "Gatavot!" breathes.
- [ ] **S-01c-2** After cooking, the card switches to "Pagatavots!" with a star that pops in (fix list #5).
- [ ] **S-01d-1** New house: the tasks rise in. Completing a task checks its row and fills the progress bar.

### 02 Ko ēdam / Idejas
- [ ] **S-02a-1** Composer: sections 1–6 rise in, chips and segments pop, and the guest stepper number rolls.
- [ ] **S-02a-2** "Dalīt kārtis!" breathes.
- [ ] **S-02a-3** The button shows a spinner while loading and keeps its text (fix list #21).
- [ ] **S-02c-1** Generating: 3 cards deal in, then bob with offset phases.
- [ ] **S-02c-2** The progress bar fills, and the status text crossfades every 2.5 s.
- [ ] **S-02d-1** 3 idejas: the side cards deal in, then the main card (delay 0.24 s). The "Labākā sakritība" stamp slams in.
- [ ] **S-02d-2** Swipe between cards: they snap with `.viewAligned`, the centred card scales 0.92 → 1, and the page dots stretch.
- [ ] **S-02d-3** Photos fade in over a shimmer, never pop in (fix list #18). "Gatavojam šo!" breathes.

### 03 Balsojums
- [ ] **S-03a-1** The cards rise in.
- [ ] **S-03a-2** A vote button sinks and **stays** pressed (pop), with a `.selection` haptic.
- [ ] **S-03a-3** The "Līderis" tag jumps to the new leader with pop, and the bottom button's title updates.
- [ ] **S-03b-1** Sakrita!: lemon full screen. The trophy pops in, the "Sakrita!" stamp slams in, and the card deals in.
- [ ] **S-03b-2** Confetti and a `.success` haptic play on appear, and the CTA breathes.
- [ ] **S-03b-3** If someone else closes the vote, the switch from 03a → 03b is animated, not instant.

### 04 Recepte
- [ ] **S-04a-1** The hero photo fades in. The title card rises in, overlapping the hero, and the rows rise in.
- [ ] **S-04a-2** ✓ ticks pop in, and "Gatavot!" breathes.
- [ ] **S-04b-1** Changing portions makes the amounts roll (`numericText`).
- [ ] **S-04b-2** The cart button pops its badge away, and a toast slides up.
- [ ] **S-04c-1** Pielāgot: the sheet slides up, and 6 tiles rise in.
- [ ] **S-04c-2** Tapping a tile presses it, the sheet dismisses, and the recipe card flips (rotation3D 180°) into the new version.

### 05 Gatavošana
- [ ] **S-05a-1** Prep: the rows rise in. A tick pops ✓, strikes the row through and fills the progress bar. "Sākt gatavot!" breathes.
- [ ] **S-05a-2** The header shows the recipe placeholder tile, not an empty beige box (fix list #28).
- [ ] **S-05b-1** Step: the step card deals in, and the progress capsule fills.
- [ ] **S-05b-2** Next: the card slides out to the left and the next one deals in. Back: the card slides out to the right.
- [ ] **S-05b-3** The pager is centred, with no clipped card (fix list #15).
- [ ] **S-05b-4** The timer ring drains **continuously**, not in 1 s ticks.
- [ ] **S-05b-5** At 0 the ring flashes lemon 3 times, with a `.success` haptic and a local notification.
- [ ] **S-05b-6** A running timer keeps counting when you go back a step and return (fix list #29).
- [ ] **S-05c-1** Help: the sheet slides up, and my bubble slides in from the right.
- [ ] **S-05c-2** A 3-dot typing bubble animates, then the AI bubble rises in.
- [ ] **S-05d-1** Līmenis pabeigts: the trophy pops in, then the rating tiles pop in (index 3–5).
- [ ] **S-05d-2** A chosen tile sinks and tilts −2°. Colours: Super is saffron, Normāli is sky and Vairs ne is tomato (fix list #24).
- [ ] **S-05d-3** "Super" → confetti and a `.success` haptic. Build 1 showed **no confetti**.

### 06 Receptes
- [ ] **S-06a-1** Tiles 3–8 rise in.
- [ ] **S-06a-2** "Pārsteidz mani": the dice spins 360°, **then** the recipe pushes.
- [ ] **S-06b-1** Gatavotas: the trophy card pops in, the rows rise in, and the stars pop in one after another.
- [ ] **S-06c-1** Empty and error states (06c, 06f, 11a): the sticker bobs, and the texts rise in.
- [ ] **S-06d-1** Import: the sticker pops in. While importing, the sticker spins, and the button shows a spinner with "Lasu recepti…".

### 07 Virtuve
Check this section only while expiry tracking stays in the app.
- [ ] **S-07a-1** The "Izglāb!" card rises in, and its 5 items pop in one by one.
- [ ] **S-07a-2** The slots rise in (index 4–9), and the timer tags stamp in.
- [ ] **S-07a-3** Expiring items and slots wiggle, with offset phases.
- [ ] **S-07a-4** Adding an item pops the new slot into the grid with a sparkle.
- [ ] **S-07c-1** New item: the food icon pops in, and its colour changes as the category is detected.
- [ ] **S-07c-2** The expiry chip pops into a date tag.
- [ ] **S-07d-1** Item sheet: the icon pops in, and it wiggles if the item is expiring.
- [ ] **S-07d-2** "Viss apēsts" dismisses the sheet, shrinks the slot to 0, and shows a toast with undo.

### 08 Pirkumi
- [ ] **S-08a-1** The mission card rises in, its bar fills, and the groups rise in.
- [ ] **S-08a-2** A tick fills the checkbox mint, pops ✓, strikes the name through, fills the bar and rolls the counter.
- [ ] **S-08a-3** The last item → confetti, "Misija izpildīta!" and a `.success` haptic.
- [ ] **S-08b-1** Store mode: the blue header slides down, and the title rises in.
- [ ] **S-08b-2** A ticked row moves to "Nopirkts" with `matchedGeometryEffect`, not with delete and insert.

### 09 Plāns
- [ ] **S-09a-1** Rows 1–7 rise in, and the today badge has `pulseRing`.
- [ ] **S-09a-2** The bar behind the status bar fades in on scroll, and only one title shows (fix list #13, #14).
- [ ] **S-09b-1** AI plan sheet: the sticker pops in and bobs, and the number tiles pop in.
- [ ] **S-09b-2** Choosing a number closes the sheet. Then **only the empty days** fill one by one with `dealIn`: skeleton first, then the title (fix list #1).

### 10 Mēs
- [ ] **S-10a-1** Member cards rise in, the avatars bob (offset), and the invite stickers wiggle.
- [ ] **S-10b-1** Invite: the code letters pop in one by one.
- [ ] **S-10b-2** Copy shows the toast "Kods nokopēts".
- [ ] **S-10b-3** A new code flips the letters (rotation3D on X) to the new code.
- [ ] **S-10c-1** Profile and settings: the groups rise in, tag add and remove pops, and the priority tiles work as in 00c.

### 11 System states
- [ ] **S-11b-1** Toast: as in A-16.
- [ ] **S-11c-1** Confirm: the sheet slides up, and the warning sticker pops in, then wiggles.
- [ ] **S-11c-2** A `.warning` haptic fires when the confirmation appears.

### 12 Švīko
- [ ] **S-12a-1** The back card deals in, then the front card.
- [ ] **S-12a-2** The next card is visible peeking behind the top one (fix list #20).
- [ ] **S-12a-3** Drag: the card follows the finger 1:1 and rotates up to ±12° at full width. The "GARŠO!" or "NĒ!" stamp fades in with drag progress.
- [ ] **S-12a-4** At the 35 % threshold there is an `.impact(.light)` haptic, once per crossing.
- [ ] **S-12a-5** Release past 35 %, or a fling faster than 800 pt/s, flies the card off (0.42 s ease-in). A shorter release springs back.
- [ ] **S-12a-6** After a fly-off, the next card scales 0.95 → 1, and its photo is already loaded (preload the next 2).
- [ ] **S-12a-7** The ✕ and ♥ buttons do the same fly-off as a swipe.
- [ ] **S-12c-1** Picks: the cards deal in one by one.
- [ ] **S-12d-1** Reminder: the bell toast slides in from the right, and the bell wiggles.

### 13 Garšas tests
- [ ] **S-13a-1** Start: the sticker pops in and bobs, the stepper number rolls, and "Sākt testu!" breathes.
- [ ] **S-13b-1** Answering: the cards rise in.
- [ ] **S-13b-2** Choosing a dot fills it with pop, crossfades the label, auto-scrolls to the next card and fills the progress capsule.
- [ ] **S-13c-1** Waiting: the hourglass bobs and flips 180° every 3 s, and the avatars pop in.
- [ ] **S-13c-2** When someone answers, their avatar gets a ✓ pop and a `.selection` haptic.
- [ ] **S-13d-1** Result: lilac full screen, the card deals in, and the reason rises in.
- [ ] **S-13d-2** Confetti and a `.success` haptic play, and the CTA breathes.

---

## C. Haptics

- [ ] **H-01** Any press gives `.impact(weight: .light)`. It comes from the button styles, so don't add a second one.
- [ ] **H-02** A chip, toggle, checkbox, vote or tab change gives `.selection`.
- [ ] **H-03** These give `.success`:
  - vote match;
  - cook done with "Super";
  - quiz result;
  - shopping list complete;
  - timer done;
  - onboarding done.
- [ ] **H-04** An invalid action (4th priority, wrong code) gives `.error`. Only the 4th-priority tap gives `.warning`, as in 00c.
- [ ] **H-05** A destructive confirmation gives `.warning` when it appears.
- [ ] **H-06** No double haptics, and no haptic on screen appear except the celebrations.

## D. Reduce Motion on

- [ ] **D-01** All entrances become a 0.2 s fade, with no movement or scale.
- [ ] **D-02** Wiggle, pulse, bob, breathe and confetti are off.
- [ ] **D-03** Haptics still fire.
- [ ] **D-04** The Švīko drag still works: the card follows the finger (that is direct manipulation, not decoration). The fly-off can be a quick fade.
- [ ] **D-05** The card flip (04c) and code flip (10b) become crossfades.

## E. Performance and polish

- [ ] **E-01** There are no hitches over 1 frame in Instruments on entrances, the Švīko drag, confetti or the cook pager.
- [ ] **E-02** On 120 Hz iPhones (ProMotion), springs look smooth.
- [ ] **E-03** Confetti stops drawing after 3.6 s (`TimelineView` stops), and CPU use returns to idle.
- [ ] **E-04** Rotating to landscape and back, or entering the app from the background, doesn't leave a view stuck half-animated (opacity 0, offset).
- [ ] **E-05** Dynamic Type XXL: entrance offsets still look right, and nothing animates outside the screen edges.

---

## Sign-off

| Area | Developer ✓ | Tested on device ✓ | Notes |
|---|---|---|---|
| A. Motion kit and global | | | |
| 00 Onboarding | | | |
| 01 Šovakar | | | |
| 02 Ko ēdam / Idejas | | | |
| 03 Balsojums | | | |
| 04 Recepte | | | |
| 05 Gatavošana | | | |
| 06 Receptes | | | |
| 07 Virtuve | | | |
| 08 Pirkumi | | | |
| 09 Plāns | | | |
| 10 Mēs | | | |
| 11 System states | | | |
| 12 Švīko | | | |
| 13 Garšas tests | | | |
| C. Haptics | | | |
| D. Reduce Motion | | | |
| E. Performance | | | |
