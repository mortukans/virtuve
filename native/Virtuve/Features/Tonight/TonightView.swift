//  TonightView.swift — 01 Šovakar (tab 1 root): 01a default, 01b live vote/quiz,
//  01c dinner decided, 01d new household. Spec: specs/01-Sovakar.md, mockups v2-01a…d.
//
//  Order of blocks (each hidden when empty): header (household pill + bell) · greeting ·
//  live cards · "Šovakar ēd" · "Ātrās idejas" · game-mode tiles (Švīko, Garšas tests) ·
//  "Sākuma uzdevumi" (new house) OR "Šīs nedēļas ceļš". Tonight's decided dish is shown
//  on the week plan (TonightDishSection), not here.

import SwiftUI

struct TonightView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    var body: some View {
        Group {
            if model.household == nil {
                NoHouseholdView(color: Palette.accent)
            } else {
                content
            }
        }
        .background(Palette.bg.ignoresSafeArea())
        .overlay {
            if celebrate {
                ConfettiView().ignoresSafeArea().allowsHitTesting(false)
            }
        }
        .navigationTitle("Šovakar")
        .toolbar(.hidden, for: .navigationBar)
        .task(id: celebrationKey) { await celebrateFirstLoadIfNeeded() }
    }

    // MARK: first load after onboarding (00d → 01): confetti once

    private static let celebrateKey = "virtuve.celebrateFirstLoad"
    @State private var celebrate = false

    /// Re-evaluated when the household appears and when the onboarding cover goes away.
    private var celebrationKey: String { "\(model.householdID ?? "-")|\(router.cover == nil)" }

    private func celebrateFirstLoadIfNeeded() async {
        guard model.household != nil, router.cover == nil,
              UserDefaults.standard.bool(forKey: Self.celebrateKey) else { return }
        UserDefaults.standard.removeObject(forKey: Self.celebrateKey)
        // Unstructured so a `.task(id:)` restart can't cancel it halfway (confetti stuck on).
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)   // let the cover finish sliding away
            celebrate = true
            Haptics.success()
            try? await Task.sleep(nanoseconds: 3_600_000_000)
            celebrate = false
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                TonightHeader().modifier(TonightFadeIn())   // S-01a-1: header fades in
                greeting.riseIn(0)
                stateBody
            }
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .refreshable { await model.refreshAll() }
        .task { await model.loadLibraryIfNeeded() }
    }

    private var greeting: some View {
        Text("\(Day.greeting())! Ko ēdam šovakar?")
            .font(.vLargeTitle)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Space.lg)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("tonight.greeting")
    }

    @ViewBuilder private var stateBody: some View {
        switch model.loadState {
        case .failed:
            ErrorState { Task { await model.refreshAll() } }
                .frame(maxWidth: .infinity)
                .padding(.top, Space.xl)
        case .idle, .loading:
            loadingBody
        case .loaded:
            loadedBody
        }
    }

    private var loadingBody: some View {
        VStack(spacing: Space.lg) {
            SkeletonCard(imageHeight: 60).riseIn(1)
            SkeletonCard(imageHeight: 140).riseIn(2)
            SkeletonCard(imageHeight: 90).riseIn(3)
        }
        .padding(.horizontal, Space.md)
    }

    // MARK: loaded

    private var isNewHouse: Bool {
        model.history.isEmpty && !TonightStartTask.all.allSatisfy { isDone($0) }
    }

    private func isDone(_ task: TonightStartTask) -> Bool {
        if model.startTasksDone.contains(task.key) { return true }
        switch task {
        case .food: return !model.kitchenItems.isEmpty
        case .invite: return model.members.count > 1
        case .plan: return model.plan.contains { $0.planDate >= Day.todayISO && $0.hasRecipe }
        }
    }

    private var hasLive: Bool { model.activeVote?.isOpen == true || model.activeTaste != nil }

    /// Number of live cards (open vote, running quiz) shown above the attendance card.
    private var liveCount: Int {
        (model.activeVote?.isOpen == true ? 1 : 0) + (model.activeTaste != nil ? 1 : 0)
    }

    @ViewBuilder private var loadedBody: some View {
        let newHouse = isNewHouse
        // A-10: an open vote brings its own two loops (sticker wiggle + "Balsot" pulse), so the
        // mode-tile wiggles and the today-node pulse rest while it is shown.
        let liveLoops = model.activeVote?.isOpen == true
        // Cards 1…5 land one after another (riseIn index 0 is the greeting). The kit caps the
        // fade delay, so later cards never sit invisible while waiting for their turn.
        let attendanceIndex = 1 + liveCount
        let ideasIndex = attendanceIndex + (model.members.isEmpty ? 0 : 1)
        // Tonight's decided/cooked dish lives on the week plan (TonightDishSection), so the
        // home screen always keeps its game modes: ideas · Švīko · Garšas tests.
        VStack(spacing: Space.lg) {
            if hasLive {
                TonightLiveCards(startIndex: 1)
            }
            if !model.members.isEmpty {
                TonightAttendanceCard().riseIn(attendanceIndex)
            }
            TonightIdeasCard(photos: ideaPhotos) { router.present(.composer(ComposerSeed())) }
                .riseIn(ideasIndex)
            TonightModeTiles(loopsActive: !liveLoops).riseIn(ideasIndex + 1)
            if newHouse {
                TonightStartTasks(done: TonightStartTask.all.filter { isDone($0) }).riseIn(ideasIndex + 2)
            } else {
                TonightWeekPath(pulsesToday: !liveLoops).riseIn(ideasIndex + 2)
            }
        }
        .padding(.horizontal, Space.md)
    }

    /// Three photos for the "Ātrās idejas" card (library recipes with images, stable order).
    private var ideaPhotos: [Recipe] {
        let source = model.library.isEmpty ? model.savedRecipes : model.library
        return Array(source.filter { $0.imageURL != nil }.prefix(3))
    }
}

/// S-01a-1 "header fade": opacity only (no movement), so the pill + bell just settle in.
private struct TonightFadeIn: ViewModifier {
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .onAppear { withAnimation(Motion.standard) { shown = true } }
    }
}

// MARK: - Header: household pill + reminder bell

private struct TonightHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var reminderOn = LocalNotifications.reminderEnabled
    @State private var busy = false

    var body: some View {
        HStack(alignment: .center) {
            pill
            Spacer(minLength: Space.sm)
            RoundButton(systemImage: reminderOn ? "bell.fill" : "bell",
                        accessibilityLabel: reminderOn ? "Izslēgt atgādinājumu 12:00" : "Ieslēgt atgādinājumu 12:00",
                        fill: reminderOn ? Palette.accent : Palette.surface) { toggleReminder() }
                .disabled(busy)
                .accessibilityIdentifier("tonight.bell")
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.xs)
    }

    @ViewBuilder private var pill: some View {
        if model.households.count > 1 {
            Menu {
                ForEach(model.households) { h in
                    Button {
                        Task { await model.selectHousehold(h.id) }
                    } label: {
                        if h.id == model.householdID {
                            Label(h.name, systemImage: "checkmark")
                        } else {
                            Text(h.name)
                        }
                    }
                }
                Divider()
                Button { router.select(.household) } label: { Label("Mūsu komanda", systemImage: "person.2") }
            } label: {
                pillLabel(chevron: true)
            }
            .accessibilityIdentifier("tonight.household")
        } else {
            Button { router.select(.household) } label: { pillLabel(chevron: false) }
                .buttonStyle(ChunkyPressStyle(shadow: 2))
                .accessibilityIdentifier("tonight.household")
        }
    }

    private func pillLabel(chevron: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "house").font(.system(size: 15, weight: .bold))
            Text(model.household?.name ?? "").font(.vBody).lineLimit(1)
            if chevron { Image(systemName: "chevron.down").font(.caption.weight(.bold)) }
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 16)
        .frame(minHeight: 40)
        .background(Palette.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
        .contentShape(Capsule())
        .accessibilityLabel(Text("Mājsaimniecība: \(model.household?.name ?? "")"))
    }

    private func toggleReminder() {
        let want = !reminderOn
        busy = true
        Task {
            let outcome = await TonightReminder.set(want)
            busy = false
            switch outcome {
            case .on:
                reminderOn = true
                model.toast(TonightReminder.onText, systemImage: "bell")
            case .off:
                reminderOn = false
                model.toast(TonightReminder.offText, systemImage: "bell.slash")
            case .denied:
                reminderOn = false
                model.toast(TonightReminder.deniedText, actionTitle: "Atvērt") { LocalNotifications.openSettings() }
            }
        }
    }
}

// MARK: - 01b live cards (vote first, then quiz)

private struct TonightLiveCards: View {
    /// riseIn index of the first live card (each card gets its own index).
    var startIndex = 0
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    var body: some View {
        let voteOpen = model.activeVote?.isOpen == true
        VStack(spacing: Space.md) {
            if let vote = model.activeVote, vote.isOpen {
                voteCard(vote).riseIn(startIndex)
            }
            if let test = model.activeTaste {
                quizCard(test).riseIn(startIndex + (voteOpen ? 1 : 0))
            }
        }
    }

    private var voterCount: Int { max(1, model.members.filter { $0.userId != nil }.count) }

    private func voteCard(_ vote: VoteSession) -> some View {
        let voted = vote.voterIDs.contains(model.userID ?? "-")
        let starter = vote.createdBy == model.userID ? "Tu sāki" : "\(model.memberByUser(vote.createdBy)?.displayName ?? "Kāds") sāka"
        let line = "\(starter) · \(vote.voterIDs.count) no \(max(voterCount, vote.voterIDs.count)) nobalsoja"
        return Button { router.present(.vote(sessionID: vote.id)) } label: {
            HStack(spacing: Space.sm) {
                TonightIconSticker(systemImage: "person.2", fill: Palette.surface, size: 52).wiggle()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Balsojums notiek!").font(.vCardTitle).lineLimit(1).minimumScaleFactor(0.8)
                    Text(line).font(.vSub).lineLimit(2)
                        .rollingNumber()
                        .animation(Motion.standard, value: vote.voterIDs.count)
                }
                Spacer(minLength: 4)
                if voted {
                    Image(systemName: "chevron.right").font(.headline.weight(.bold))
                } else {
                    Text("Balsot").font(.vButton)
                        .padding(.horizontal, 18).frame(height: 46)
                        .background(Palette.lemon, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
                        .background(Capsule().fill(Palette.ink).offset(y: 3))
                        .pulseRing(color: Palette.lemon)
                }
            }
            .foregroundStyle(Palette.ink)
            .padding(Space.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sticker(Palette.sky, radius: Radius.card, shadow: 5)
        }
        .buttonStyle(ChunkyPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(voted ? Text("Atvērt balsojumu") : Text("Balsot"))
        .accessibilityIdentifier("tonight.liveVote")
    }

    private func quizCard(_ test: TasteTest) -> some View {
        let answered = test.answered(by: model.userID)
        let starter = test.createdBy == model.userID ? "Tu sāki" : "\(test.createdByName.isEmpty ? "Kāds" : test.createdByName) sāka"
        let line = answered ? "\(starter) · gaidām pārējos" : "\(starter) · tava kārta!"
        return Button { router.push(.tasteQuiz(id: test.id)) } label: {
            HStack(spacing: Space.sm) {
                TonightIconSticker(systemImage: "sparkles", fill: Palette.grape, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Garšas tests").font(.vCardTitle)
                    Text(line).font(.vSub).lineLimit(2)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.headline.weight(.bold))
            }
            .foregroundStyle(Palette.ink)
            .padding(Space.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sticker(Palette.grapeSoft, radius: Radius.card, shadow: 5)
        }
        .buttonStyle(ChunkyPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tonight.liveQuiz")
    }
}

// MARK: - "Šovakar ēd" attendance

private struct TonightAttendanceCard: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    var body: some View {
        HStack(alignment: .center, spacing: Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Šovakar ēd").font(.vCardTitle)
                Text("\(model.eatersTonight.count) no \(model.members.count)")
                    .font(.vSub).foregroundStyle(Palette.label2).rollingNumber()
                    .animation(Motion.standard, value: model.eatersTonight.count)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            ViewThatFits(in: .horizontal) {
                avatars
                ScrollView(.horizontal, showsIndicators: false) { avatars }
            }
        }
        .padding(.leading, Space.lg).padding(.trailing, Space.md).padding(.vertical, Space.md)
        .sticker(radius: Radius.card, shadow: 5)
    }

    private var avatars: some View {
        HStack(spacing: 4) {
            ForEach(model.members) { m in
                AttendanceToggle(name: m.displayName, initial: m.initial, color: model.color(for: m), isEating: binding(m))
                    // The flip lands after the async save, outside the toggle's withAnimation:
                    // pop the ✓ badge / desaturation when the value actually changes (S-01a-3).
                    .animation(Motion.pop, value: model.isHomeTonight(m))
                    .accessibilityIdentifier("tonight.attendance.\(m.displayName)")
            }
            if model.members.count == 1 {
                Button { router.present(.invite) } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "plus").font(.system(size: 20, weight: .bold))
                            .frame(width: 44, height: 44)
                            .overlay(Circle().strokeBorder(Palette.ink, style: StrokeStyle(lineWidth: 2, dash: [5, 4])))
                        Text("Uzaicināt").font(.vCaption).foregroundStyle(Palette.label3)
                    }
                    .frame(minWidth: 58)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Uzaicināt mājiniekus"))
                .accessibilityIdentifier("tonight.invite")
            }
        }
    }

    private func binding(_ m: Member) -> Binding<Bool> {
        Binding(get: { model.isHomeTonight(m) },
                set: { value in Task { await model.setTonight(m, home: value) } })
    }
}

// MARK: - "Ātrās idejas" game-mode card (the screen's ONE primary action)

private struct TonightIdeasCard: View {
    let photos: [Recipe]
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: Space.xs) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Label("3 IDEJAS", systemImage: "bolt.fill")
                        .font(.vCaption)
                        .padding(.horizontal, 12).frame(height: 30)
                        .background(Palette.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
                    Text("Ātrās idejas").font(.vLargeTitle).lineLimit(2).minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("AI izvēlas 3 ēdienus no tā, kas mājās").font(.vSub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                TonightPhotoFan(photos: photos)
                    .frame(width: 136, height: 150)
            }
            .foregroundStyle(Palette.ink)
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sticker(Palette.accent, radius: Radius.card, shadow: 5)
        }
        .buttonStyle(ChunkyPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Ātrās idejas. AI izvēlas 3 ēdienus no tā, kas mājās"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("tonight.ideas")
    }
}

/// Three overlapping food photos dealt onto the "Ātrās idejas" card.
private struct TonightPhotoFan: View {
    let photos: [Recipe]
    private let slots: [(x: CGFloat, y: CGFloat, angle: Double, size: CGFloat)] = [
        (18, -26, 8, 92), (-30, 34, -6, 74), (34, 36, 10, 80),
    ]
    private let fallback: [(String, Color)] = [("fork.knife", Palette.mint), ("carrot", Palette.tomato), ("fish", Palette.sky)]

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                tile(i)
                    .frame(width: slots[i].size, height: slots[i].size)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.ink).offset(y: 3))
                    .rotationEffect(.degrees(slots[i].angle))
                    .offset(x: slots[i].x, y: slots[i].y)
                    .dealIn(i)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func tile(_ i: Int) -> some View {
        if i < photos.count {
            RecipeImage(url: photos[i].imageURL, title: "")
        } else {
            ZStack {
                fallback[i].1
                Image(systemName: fallback[i].0).font(.system(size: 30, weight: .bold)).foregroundStyle(Palette.ink)
            }
        }
    }
}

// MARK: - Game-mode tiles: Švīko + Garšas tests

private struct TonightModeTiles: View {
    /// Off while another live loop needs the attention budget (A-10).
    var loopsActive = true
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    var body: some View {
        HStack(spacing: Space.md) {
            TonightModeTile(title: "Švīko", subtitle: "Garšo vai nē?", symbol: "heart.fill", fill: Palette.pink,
                            wiggles: loopsActive, wigglePhase: 0) {
                router.push(.game)
            }
            .accessibilityIdentifier("tonight.game")
            // Half a wiggle period (2.6 s) later, so the two stickers take turns (offset phases).
            TonightModeTile(title: "Garšas tests", subtitle: "Visi atbild, AI izlemj", symbol: "sparkles", fill: Palette.grape,
                            wiggles: loopsActive, wigglePhase: 1.3) {
                router.push(.tasteQuiz(id: model.activeTaste?.id))
            }
            .accessibilityIdentifier("tonight.quiz")
        }
    }
}

private struct TonightModeTile: View {
    let title: String
    let subtitle: String
    let symbol: String
    let fill: Color
    var wiggles = true
    /// Seconds to hold the wiggle loop back, to offset it from the neighbouring tile.
    var wigglePhase: Double = 0
    let action: () -> Void
    @State private var wiggleOn = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                TonightIconSticker(systemImage: symbol, fill: Palette.surface, size: 50)
                    .wiggle(isActive: wiggles && wiggleOn)
                Spacer(minLength: Space.md)
                Text(title).font(.vCardTitle).lineLimit(1).minimumScaleFactor(0.7)
                Text(subtitle).font(.vSub).lineLimit(2).minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Palette.ink)
            .padding(Space.md)
            .frame(maxWidth: .infinity, minHeight: 156, alignment: .topLeading)
            .sticker(fill, radius: Radius.card, shadow: 5)
        }
        .buttonStyle(ChunkyPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(title). \(subtitle)"))
        .accessibilityAddTraits(.isButton)
        .task(id: wiggles) {
            // (Re)start both tiles' loops together on every appear, each after its own phase.
            wiggleOn = false
            guard wiggles else { return }
            try? await Task.sleep(nanoseconds: UInt64((0.05 + wigglePhase) * 1_000_000_000))
            if !Task.isCancelled { wiggleOn = true }
        }
    }
}

// MARK: - 01c decided: tonight's dish (shown at the top of the week plan)

/// Tonight's decided or cooked dish; renders nothing when tonight is still open.
struct TonightDishSection: View {
    @Environment(AppModel.self) private var model

    /// Today's cooked meal (history), preferring tonight's planned dish.
    private var cookedTonight: MealHistoryEntry? {
        let today = Day.todayISO
        let cooked = model.history.filter { !$0.recipeId.isEmpty && $0.cookedOn.hasPrefix(today) }
        if let id = model.tonightRecipeID, let e = cooked.first(where: { $0.recipeId == id }) { return e }
        return cooked.first
    }

    var body: some View {
        let cooked = cookedTonight
        if let dishID = cooked?.recipeId ?? model.tonightRecipeID {
            TonightDecidedCard(recipeID: dishID, cooked: cooked)
                .dealIn(0)   // S-01c-1: the dish card is dealt in; the stamp slams after it
        }
    }
}

private struct TonightDecidedCard: View {
    let recipeID: String
    /// Today's history entry once the dish is cooked → "Pagatavots!" state.
    let cooked: MealHistoryEntry?
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var recipe: Recipe?
    @State private var stampShown = false

    private var isCooked: Bool { cooked != nil }

    private var title: String {
        if let t = recipe?.title { return t }
        if let t = cooked?.recipeTitle, !t.isEmpty { return t }
        if model.tonightEntry?.recipeId == recipeID, let t = model.tonightEntry?.recipeTitle { return t }
        return "Šovakar"
    }

    /// Where the dish came from — only when this device knows it (no guessing).
    private var source: TonightDishSource? {
        if let s = TonightDishSource.current(recipeID: recipeID) { return s }
        return model.votedRecipeIDs.contains(recipeID) ? .vote : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { router.push(.recipe(id: recipeID)) } label: { photo }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Atvērt recepti \(title)"))
                .accessibilityIdentifier("tonight.dish")
            Rectangle().fill(Palette.ink).frame(height: Size.outline)
            details
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .sticker(radius: Radius.card, shadow: 5)
        .task(id: recipeID) {
            if recipe?.id != recipeID { recipe = model.recipeCache[recipeID] }
            recipe = (try? await model.recipe(recipeID)) ?? recipe
        }
        .onAppear { showStamp(delay: 0.3) }
        .onChange(of: isCooked) { _, _ in
            // Re-stamp when the dish flips to "Pagatavots!". Hide first and show on a later
            // frame: false → true in one update would be coalesced and never animate.
            stampShown = false
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 50_000_000)
                showStamp(delay: 0.1)
            }
        }
    }

    private func showStamp(delay: Double) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Motion.pop.delay(delay)) { stampShown = true }
    }

    private var photo: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 190)
            .overlay { RecipeImage(url: recipe?.imageURL, title: title) }
            .clipped()
            .contentShape(Rectangle())
            .overlay(alignment: .topLeading) {
                if let source { sourceTag(source).padding(Space.sm) }
            }
            .overlay(alignment: .topTrailing) { stamp.padding(Space.sm) }
    }

    private func sourceTag(_ source: TonightDishSource) -> some View {
        Label(source.title, systemImage: source.symbol)
            .font(.vCaption)
            .foregroundStyle(Palette.ink)
            .lineLimit(1)
            .padding(.horizontal, 12).frame(height: 32)
            .background(Palette.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
            .accessibilityIdentifier("tonight.dish.source")
    }

    private var stamp: some View {
        let text: String = isCooked ? "PAGATAVOTS!" : "IZLEMTS!"
        let symbol: String = isCooked ? "star.fill" : "checkmark"
        return Label(text, systemImage: symbol)
            .font(.vCaption)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 12).frame(height: 32)
            .background(isCooked ? Palette.lemon : Palette.mint, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
            .background(Capsule().fill(Palette.ink).offset(y: 3))
            .rotationEffect(.degrees(-6))
            .scaleEffect(stampShown || reduceMotion ? 1 : 2.2)
            .opacity(stampShown ? 1 : 0)
            .accessibilityLabel(isCooked ? Text("Pagatavots") : Text("Izlemts"))
    }

    @ViewBuilder private var details: some View {
        if let cooked {
            cookedDetails(cooked)
        } else {
            decidedDetails
        }
    }

    // MARK: cooked ("Pagatavots!")

    private func cookedDetails(_ entry: MealHistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("ŠOVAKAR ĒDAM").font(.vCaption).foregroundStyle(Palette.label2).tracking(0.4)
            Text(title).font(.vTitle).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.sm) {
                TonightIconSticker(systemImage: "star.fill", fill: Palette.lemon, size: 52)
                    .popIn(delay: 0.2)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Pagatavots!").font(.vCardTitle)
                    if let rating = entry.rating {
                        TonightChip(text: rating.title, systemImage: rating.symbol, fill: ratingFill(rating))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, Space.xxs)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("tonight.cooked")
        }
        .padding(Space.lg)
    }

    private func ratingFill(_ rating: MealRating) -> Color {
        switch rating {
        case .love: Palette.accent
        case .ok: Palette.sky
        case .never: Palette.tomato
        }
    }

    // MARK: decided ("IZLEMTS!")

    private var decidedDetails: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("ŠOVAKAR ĒDAM").font(.vCaption).foregroundStyle(Palette.label2).tracking(0.4)
            Text(title).font(.vTitle).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            meta
            HStack(spacing: Space.sm) {
                Button { router.startCooking(recipeID: recipeID) } label: {
                    VButtonLabel(title: "Gatavot!", systemImage: "flame")
                }
                .buttonStyle(.vPrimary)
                .breathe()
                .accessibilityIdentifier("tonight.cook")
                Button { router.present(.composer(ComposerSeed())) } label: { VButtonLabel(title: "Mainīt") }
                    .buttonStyle(.vSecondary)
                    .frame(width: 118)
                    .accessibilityIdentifier("tonight.change")
            }
            .padding(.top, Space.xs)
        }
        .padding(Space.lg)
    }

    @ViewBuilder private var meta: some View {
        if let recipe {
            let have = TonightHave(recipe, haveNames: model.haveNames)
            FlowLayout(spacing: Space.xs) {
                TonightChip(text: RecipeInfo.minutes(recipe.timeTotalMin), systemImage: "clock")
                if have.total > 0 {
                    TonightChip(text: have.haveText, systemImage: "checkmark", fill: Palette.mintSoft)
                }
                if let buy = have.buyText {
                    TonightChip(text: buy, systemImage: "cart", fill: Palette.lemonSoft)
                }
            }
        }
    }
}

// MARK: - 01d "Sākuma uzdevumi"

enum TonightStartTask: String, CaseIterable {
    case food, invite, plan
    static let all: [TonightStartTask] = [.food, .invite, .plan]
    var key: String { rawValue }

    var title: String {
        switch self {
        case .food: "Pievieno produktus"
        case .invite: "Uzaicini mājiniekus"
        case .plan: "Saplāno nedēļu"
        }
    }
    var subtitle: String {
        switch self {
        case .food: "Idejas būs no tā, kas mājās"
        case .invite: "Kopīga virtuve un saraksts"
        case .plan: "AI izvēlēsies vakariņas"
        }
    }
    var symbol: String {
        switch self {
        case .food: "refrigerator"
        case .invite: "person.badge.plus"
        case .plan: "calendar"
        }
    }
    var tint: Color {
        switch self {
        case .food: Palette.mint
        case .invite: Palette.grape
        case .plan: Palette.sky
        }
    }
}

private struct TonightStartTasks: View {
    let done: [TonightStartTask]
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text("Sākuma uzdevumi").font(.vCardTitle)
                Spacer()
                Text("\(done.count) / \(TonightStartTask.all.count)")
                    .font(.vSub).monospacedDigit().rollingNumber()
                    .animation(Motion.fill, value: done.count)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Palette.lemonSoft, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
            }
            .accessibilityElement(children: .combine)
            TonightProgressBar(fraction: Double(done.count) / Double(TonightStartTask.all.count))
            ForEach(Array(TonightStartTask.all.enumerated()), id: \.element) { i, task in
                row(task).riseIn(i + 1)
            }
        }
        .padding(Space.lg)
        .sticker(radius: Radius.card, shadow: 5)
    }

    private func row(_ task: TonightStartTask) -> some View {
        let isDone = done.contains(task)
        return Button { open(task) } label: {
            HStack(spacing: Space.sm) {
                TonightIconSticker(systemImage: isDone ? "checkmark" : task.symbol,
                                   fill: isDone ? Palette.mintSoft : task.tint, size: 50)
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title).font(.vBody).strikethrough(isDone)
                    Text(task.subtitle).font(.vSub).foregroundStyle(Palette.label2)
                }
                Spacer(minLength: 4)
                Image(systemName: isDone ? "checkmark.circle.fill" : "chevron.right")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(isDone ? Palette.freshText : Palette.ink)
            }
            .foregroundStyle(Palette.ink)
            .padding(Space.sm)
            .background(Palette.bg, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
            .opacity(isDone ? 0.6 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 2))
        .accessibilityElement(children: .combine)
        .accessibilityValue(isDone ? Text("Izdarīts") : Text(""))
        .accessibilityIdentifier("tonight.task.\(task.key)")
    }

    private func open(_ task: TonightStartTask) {
        switch task {
        case .food: router.present(.addFood)
        case .invite: router.present(.invite)
        case .plan: router.push(.weekPlan)
        }
        withAnimation(Motion.fill) { _ = model.startTasksDone.insert(task.key) }
    }
}

// MARK: - "Šīs nedēļas ceļš" week path (Mon–Sun)

struct TonightWeekPath: View {
    /// Today's `pulseRing`; off while a live vote owns the loop budget (A-10).
    var pulsesToday = true
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    struct Node: Identifiable {
        let id: String
        let date: Date
        /// Same per-day state as the 09a plan rows (`TonightDayState`).
        let kind: TonightDayState
        let isToday: Bool
    }

    private var nodes: [Node] {
        let today = Day.todayISO
        return TonightWeek.currentWeekDays().map { d in
            let iso = Day.iso(d)
            return Node(id: iso, date: d, kind: TonightDayState.of(iso, model: model), isToday: iso == today)
        }
    }

    var body: some View {
        let list = nodes
        let stars = list.filter { $0.kind == .cooked }.count
        return Button { router.push(.weekPlan) } label: {
            VStack(alignment: .leading, spacing: Space.lg) {
                HStack {
                    Text("Šīs nedēļas ceļš").font(.vCardTitle)
                    Spacer()
                    HStack(spacing: 6) {
                        Image(systemName: "star.fill").foregroundStyle(Palette.freshText)
                        Text("\(stars) no 7").monospacedDigit().rollingNumber()
                            .animation(Motion.standard, value: stars)
                    }
                    .font(.vSub)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Palette.mintSoft, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
                }
                path(list)
            }
            .foregroundStyle(Palette.ink)
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sticker(radius: Radius.card, shadow: 5)
        }
        .buttonStyle(ChunkyPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Šīs nedēļas ceļš. \(stars) no 7 vakariņām pagatavotas. Atvērt nedēļas plānu"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("tonight.week")
    }

    private func path(_ list: [Node]) -> some View {
        ZStack(alignment: .top) {
            Line()
                .stroke(Palette.separator, style: StrokeStyle(lineWidth: 3, dash: [6, 5]))
                .frame(height: 3)
                .padding(.horizontal, 24)
                .padding(.top, 29)
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, node in
                    VStack(spacing: 6) {
                        TonightPathNode(node: node, pulses: pulsesToday)
                            .frame(height: 60)
                            .popIn(delay: 0.05 * Double(i))
                        Text(node.isToday ? "Šodien" : Day.weekdayInitial(node.date))
                            .font(.vCaption)
                            .foregroundStyle(node.isToday ? Palette.ink : Palette.label2)
                            .lineLimit(1).fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        // Seven day names side by side: beyond this size they pushed the whole page off both edges.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: 0, y: rect.midY))
                p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }
}

private struct TonightPathNode: View {
    let node: TonightWeekPath.Node
    var pulses = true

    /// Today is the big "you are here" node, drawn with the day's real state (09a parity):
    /// star = cooked · walker = eating out · no-sign = not cooking · fork = planned/undecided.
    private var todaySymbol: String { node.kind == .empty ? "fork.knife" : node.kind.symbol }
    private var todayFill: Color {
        switch node.kind {
        case .cooked: Palette.mint
        case .eatingOut, .notCooking: Palette.fill
        case .planned, .empty: Palette.accent
        }
    }
    private var todayIcon: Color {
        switch node.kind {
        case .cooked: .white
        case .eatingOut, .notCooking: Palette.label2
        case .planned, .empty: Palette.ink
        }
    }

    var body: some View {
        if node.isToday {
            Image(systemName: todaySymbol)
                .font(.system(size: 22, weight: .black))
                .foregroundStyle(todayIcon)
                .frame(width: 54, height: 54)
                .background(todayFill, in: Circle())
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
                .background(Circle().fill(Palette.ink).offset(y: 3))
                .pulseRing(color: node.kind == .cooked ? Palette.mint : Palette.accent, isActive: pulses)
        } else {
            switch node.kind {
            case .cooked:
                circle(symbol: "star.fill", fill: Palette.mint, icon: .white, solid: true)
            case .eatingOut:
                circle(symbol: "figure.walk", fill: Palette.fill, icon: Palette.label2, solid: true)
            case .notCooking:
                circle(symbol: "nosign", fill: Palette.fill, icon: Palette.label2, solid: true)
            case .planned:
                circle(symbol: "fork.knife", fill: Palette.surface, icon: Palette.label3, solid: true)
            case .empty:
                Circle()
                    .strokeBorder(Palette.label3.opacity(0.6), style: StrokeStyle(lineWidth: 2.5, dash: [6, 5]))
                    .background(Circle().fill(Palette.surface))
                    .frame(width: 40, height: 40)
            }
        }
    }

    private func circle(symbol: String, fill: Color, icon: Color, solid: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .black))
            .foregroundStyle(icon)
            .frame(width: 40, height: 40)
            .background(fill, in: Circle())
            .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
            .background(Circle().fill(Palette.ink).offset(y: solid ? 3 : 0))
    }
}
