//  TasteQuizView.swift — 13 Garšas tests (household taste quiz).
//  Spec: specs/13-Garsas-tests.md, mockups v2-13a…d.
//
//  Routing by state: no test → 13a start · running and I haven't answered (or I'm editing) →
//  13b answering · answered → 13c waiting (polls every 4 s + watches `model.activeTaste`) ·
//  result exists → 13d result (confetti). For slot "tonight" the result becomes tonight's dish
//  (if the backend didn't already set it); for "tomorrow" it goes into tomorrow's plan.

import SwiftUI

struct TasteQuizView: View {
    let testID: String?

    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    @State private var test: TasteTest?
    @State private var loadState: LoadState = .idle
    @State private var answers: [Int?] = []
    @State private var editing = false
    @State private var starting = false
    @State private var submitting = false
    @State private var revealing = false
    @State private var handledReveal: String?
    /// When this device first saw that everyone had answered.
    @State private var allAnsweredAt: Date?
    @State private var resultRecipe: Recipe?
    @State private var slot: TasteSlot = .tonight
    @State private var questionCount = 8

    enum Phase: Equatable { case noHouse, loading, failed, start, answering, waiting, result }

    private var phase: Phase {
        if model.household == nil { return .noHouse }
        switch loadState {
        case .idle, .loading: return .loading
        case .failed: return .failed
        case .loaded: break
        }
        guard let t = test else { return .start }
        if t.isRevealed, !model.isBlocked(t) { return .result }   // blocked = still choosing
        if editing || !t.answered(by: model.userID) { return .answering }
        return .waiting
    }

    /// People who can answer (members with an account).
    private var people: [Member] { model.members.filter { $0.userId != nil } }

    private func everyoneAnswered(_ t: TasteTest) -> Bool {
        let expected = Set(people.compactMap(\.userId))
        guard !expected.isEmpty else { return false }
        return expected.isSubset(of: Set(t.answers.map(\.voter)))
    }

    private var answeredCount: Int { answers.compactMap { $0 }.count }

    var body: some View {
        let current = phase
        return phaseView(current)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background((current == .result ? Palette.grape : Palette.bg).ignoresSafeArea())
            .navigationTitle("Garšas tests")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbarBackground(current == .result ? Palette.grape : Palette.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .navigationBarBackButtonHidden(current == .result)
            .toolbar {
                ToolbarItem(placement: .principal) { principal(current) }
                if current == .result {
                    ToolbarItem(placement: .topBarLeading) {
                        RoundButton(systemImage: "xmark", accessibilityLabel: "Aizvērt", size: 42) { router.popToRoot() }
                            .accessibilityIdentifier("taste.close")
                    }
                }
            }
            .task { await load() }
            .task(id: pollKey) { await poll() }
            .task(id: test?.resultRecipeId) { await loadResultRecipe() }
            .onChange(of: model.activeTaste) { _, new in
                if let new, new.id == test?.id, !editing { test = new } else { Task { await refresh() } }
            }
            .animation(Motion.standard, value: current)
    }

    @ViewBuilder private func principal(_ current: Phase) -> some View {
        if current == .answering {
            Text("\(answeredCount) no \(answers.count)")
                .font(.vSection).monospacedDigit().rollingNumber()
                .animation(Motion.standard, value: answeredCount)
                .accessibilityAddTraits(.isHeader)
        } else {
            Text("").accessibilityHidden(true)
        }
    }

    @ViewBuilder private func phaseView(_ current: Phase) -> some View {
        switch current {
        case .noHouse:
            NoHouseholdView(color: Palette.grape)
        case .loading:
            VStack(spacing: Space.md) {
                SkeletonCard(imageHeight: 120)
                SkeletonRows(count: 3, rowHeight: 72, showsAvatar: false)
            }
            .padding(.horizontal, Space.md)
            .padding(.top, Space.md)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        case .failed:
            ErrorState { Task { loadState = .idle; await load() } }
        case .start:
            TasteStartScreen(slot: $slot, count: $questionCount, starting: starting) { Task { await start() } }
        case .answering:
            TasteAnsweringScreen(questions: test?.questions ?? [], answers: $answers, submitting: submitting,
                                 isEditing: editing) { Task { await submit() } }
        case .waiting:
            if let t = test {
                TasteWaitingScreen(test: t, people: people, revealing: revealing,
                                   reveal: { Task { await reveal() } },
                                   edit: { editing = true; prepareAnswers(t) })
            }
        case .result:
            if let t = test {
                TasteResultScreen(test: t, recipe: resultRecipe ?? t.resultRecipe,
                                  cook: { rid in router.startCooking(recipeID: rid) },
                                  open: { rid in router.push(.recipe(id: rid)) },
                                  newTest: { newTest() })
            }
        }
    }

    // MARK: loading & live refresh

    private func load() async {
        if loadState == .loaded { await refresh(); return }
        guard loadState != .loading else { return }
        loadState = .loading
        if let testID {
            do {
                let t = try await model.backend.getTasteTest(testID)
                test = t
                prepareAnswers(t)
                loadState = .loaded
                if t.isRevealed, !model.isBlocked(t) { await onRevealed(t, live: false) }
            } catch BackendError.server(let code) where code == "not_found" {
                test = nil
                loadState = .loaded
            } catch {
                loadState = .failed
            }
        } else if model.loadState == .loaded {
            // The home screen already knows the running test: show it at once (no blank page),
            // then confirm with a fresh read.
            test = model.activeTaste
            if let t = test { prepareAnswers(t) }
            loadState = .loaded
            await model.reload(.taste)
            if test == nil, !starting, let t = model.activeTaste {
                test = t
                prepareAnswers(t)
            }
        } else {
            await model.reload(.taste)
            test = model.activeTaste
            if let t = test { prepareAnswers(t) }
            loadState = .loaded
        }
    }

    private var pollKey: String? { phase == .waiting ? test?.id : nil }

    private func poll() async {
        guard pollKey != nil else { return }
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if Task.isCancelled { return }
            await refresh()
        }
    }

    private func refresh() async {
        guard let id = test?.id, !editing else { return }
        guard let t = try? await model.backend.getTasteTest(id) else { return }
        test = t
        if t.isRevealed, !model.isBlocked(t) {
            await onRevealed(t)
        } else if t.createdBy == model.userID, t.answered(by: model.userID), everyoneAnswered(t), !revealing {
            // Whoever answers last asks the AI. The starter's phone, waiting here, used to ask at the
            // same moment: two different dinners, one per phone. It only steps in if nothing comes.
            let since = allAnsweredAt ?? Date()
            allAnsweredAt = since
            if Date().timeIntervalSince(since) > 25 { await reveal() }
        } else {
            allAnsweredAt = nil
        }
    }

    private func prepareAnswers(_ t: TasteTest) {
        if let mine = t.myAnswers(model.userID), mine.count == t.questions.count {
            answers = mine.map { Optional($0) }
        } else {
            answers = Array(repeating: nil, count: t.questions.count)
        }
    }

    private func loadResultRecipe() async {
        guard let rid = test?.resultRecipeId else { resultRecipe = nil; return }
        if let r = test?.resultRecipe, r.isComplete { resultRecipe = r; return }
        resultRecipe = try? await model.recipe(rid)
    }

    // MARK: actions

    private func start() async {
        guard let hh = model.householdID, !starting else { return }
        starting = true
        do {
            let t = try await model.backend.aiTasteStart(hh, slot: slot, questions: questionCount)
            withAnimation(Motion.standard) {
                test = t
                editing = false
                handledReveal = nil
                prepareAnswers(t)
            }
            LocalNotifications.requestPermissionIfNeeded()
            await model.reload(.taste)
        } catch {
            model.failToast("Neizdevās sākt testu. Pamēģini vēlreiz.") { Task { await start() } }
        }
        starting = false
    }

    private func submit() async {
        guard let t = test, !submitting, answers.allSatisfy({ $0 != nil }) else { return }
        submitting = true
        do {
            let updated = try await model.backend.submitTasteAnswers(t.id, answers: answers.map { $0 ?? 0 })
            withAnimation(Motion.standard) {
                test = updated
                editing = false
            }
            Haptics.selection()
            await model.reload(.taste)
            if updated.isRevealed, !model.isBlocked(updated) { await onRevealed(updated) } else if everyoneAnswered(updated) { await reveal() }
        } catch {
            model.failToast("Neizdevās iesniegt atbildes.") { Task { await submit() } }
        }
        submitting = false
    }

    private func reveal() async {
        guard let t = test, !revealing else { return }
        revealing = true
        do {
            // Someone else may have asked already: show that dinner, don't pick another one.
            if let now = try? await model.backend.getTasteTest(t.id), now.isRevealed, !model.isBlocked(now) {
                withAnimation(Motion.deal) { test = now }
                await onRevealed(now)
                revealing = false
                return
            }
            let result = try await model.tasteResult(t.id)
            withAnimation(Motion.deal) { test = result }
            await onRevealed(result)
        } catch {
            model.failToast("Neizdevās izvēlēties vakariņas. Pamēģini vēlreiz.") { Task { await reveal() } }
        }
        revealing = false
    }

    /// Once per test: success haptic, and make the result tonight's (or tomorrow's) dish.
    /// `live` = decided while this screen was open; a result opened later only fills an empty day,
    /// it must not replace a dinner that was changed since.
    private func onRevealed(_ t: TasteTest, live: Bool = true) async {
        guard handledReveal != t.id else { return }
        handledReveal = t.id
        Haptics.success()
        guard let rid = t.resultRecipeId else { return }
        if let at = t.revealedAt, !at.hasPrefix(Day.todayISO) { return }   // an old result: don't touch the plan
        await model.reload(.plan)
        let day = t.slot == .tonight ? Day.todayISO : Day.isoPlus(1)
        guard live || model.isUndecided(day) || model.planEntry(day)?.recipeId == rid else { return }
        if t.slot == .tonight {
            TonightDishSource.remember(.taste, recipeID: rid)
            if model.tonightRecipeID != rid {
                var dish = t.resultRecipe
                if dish == nil { dish = try? await model.recipe(rid) }
                if let r = dish {
                    await model.setTonightDish(r, source: .taste)
                } else {
                    await model.setPlan(Day.todayISO, .recipe(rid))
                }
            }
        } else {
            let iso = Day.isoPlus(1)
            if model.planEntry(iso)?.recipeId != rid { await model.setPlan(iso, .recipe(rid)) }
        }
        await model.reload(.taste)
    }

    private func newTest() {
        withAnimation(Motion.standard) {
            test = nil
            editing = false
            answers = []
            resultRecipe = nil
            slot = .tonight
            questionCount = 8
        }
    }
}

// MARK: - 13a Start

private struct TasteStartScreen: View {
    @Binding var slot: TasteSlot
    @Binding var count: Int
    let starting: Bool
    let start: () -> Void

    private var minutesText: String {
        let m = max(1, Int((Double(count) * 7.0 / 60.0).rounded()))
        return "≈ \(Plural.count(m, "minūte", "minūtes"))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                intro
                Text("Kuram ēdienam?").font(.vSection).padding(.top, Space.sm).riseIn(3)
                StickerSegmented(options: [(TasteSlot.tonight, "Šovakar"), (TasteSlot.tomorrow, "Rīt")], selection: $slot)
                    .riseIn(4)
                Text("Cik jautājumu?").font(.vSection).padding(.top, Space.sm).riseIn(5)
                countRow.riseIn(6)
                Text("Visi mājinieki saņems paziņojumu.")
                    .font(.vCaption).foregroundStyle(Palette.label2)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Space.xs)
                    .riseIn(7)
            }
            .padding(.horizontal, Space.md)
            .padding(.bottom, Space.lg)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomActionBar {
                Button(action: start) {
                    VButtonLabel(title: starting ? "Gatavoju jautājumus…" : "Sākt testu!", systemImage: "sparkles", isLoading: starting)
                }
                .buttonStyle(.vColored(Palette.grape))
                .breathe(isActive: !starting)
                .disabled(starting)
                .accessibilityIdentifier("taste.start")
            }
        }
    }

    private var intro: some View {
        VStack(spacing: Space.sm) {
            TonightIconSticker(systemImage: "sparkles", fill: Palette.grape, size: 100, tilt: -8)
                .popIn(delay: 0.05)
                .bob()
                .padding(.top, Space.md)
                .padding(.bottom, Space.sm)
            Text(slot == .tonight ? "Garšas tests!" : "Ko gribas rīt?")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
                .riseIn(1)
            Text("Katrs atbild uz dažiem jautājumiem. AI izvēlas vienu ēdienu, kas der visiem.")
                .font(.vSub).foregroundStyle(Palette.label2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .riseIn(2)
        }
        .frame(maxWidth: .infinity)
    }

    private var countRow: some View {
        HStack(spacing: Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Plural.count(count, "jautājums", "jautājumi")).font(.vCardTitle).monospacedDigit().rollingNumber()
                Text(minutesText).font(.vSub).foregroundStyle(Palette.label2)
            }
            Spacer(minLength: 4)
            StickerStepper(value: $count, range: 5...20, label: "")
        }
        .padding(.horizontal, Space.lg).padding(.vertical, Space.md)
        .sticker(radius: Radius.card, shadow: 5)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("taste.count")
    }
}

// MARK: - 13b Answering

private struct TasteAnsweringScreen: View {
    let questions: [TasteQuestion]
    @Binding var answers: [Int?]
    let submitting: Bool
    let isEditing: Bool
    let submit: () -> Void

    private var allAnswered: Bool { !answers.isEmpty && answers.allSatisfy { $0 != nil } }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: Space.md) {
                    capsules.riseIn(0)
                    ForEach(questions.indices, id: \.self) { i in
                        TasteQuestionCard(index: i, text: questions[i].text, value: value(i)) { v in
                            choose(i, v, proxy: proxy)
                        }
                        .id(i)
                        .riseIn(min(i, 3) + 1)   // cards below the fold land with the 4th
                    }
                }
                .padding(.horizontal, Space.md)
                .padding(.bottom, Space.lg)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomActionBar {
                Button(action: submit) {
                    VButtonLabel(title: "Iesniegt atbildes", systemImage: "checkmark", isLoading: submitting)
                }
                .buttonStyle(.vColored(Palette.grape))
                .disabled(!allAnswered || submitting)
                .accessibilityIdentifier("taste.submit")
                if !allAnswered {
                    Text("Atbildi uz visiem, lai iesniegtu").font(.vCaption).foregroundStyle(Palette.label2)
                }
            }
        }
    }

    private func value(_ i: Int) -> Int? { i < answers.count ? answers[i] : nil }

    private var capsules: some View {
        HStack(spacing: 6) {
            ForEach(answers.indices, id: \.self) { i in
                Capsule()
                    .fill(answers[i] != nil ? Palette.accent : Palette.surface)
                    .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
                    .frame(height: 14)
                    .animation(Motion.fill, value: answers[i] != nil)
            }
        }
        .padding(.top, Space.xs)
        .padding(.horizontal, Space.xxs)
        .accessibilityHidden(true)
    }

    private func choose(_ i: Int, _ v: Int, proxy: ScrollViewProxy) {
        guard i < answers.count else { return }
        let wasEmpty = answers[i] == nil
        answers[i] = v
        guard wasEmpty else { return }
        let after = (i + 1..<answers.count).first { answers[$0] == nil }
        let target = after ?? answers.indices.first { answers[$0] == nil }
        guard let target else { return }
        Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            withAnimation(Motion.standard) { proxy.scrollTo(target, anchor: .center) }
        }
    }
}

private struct TasteQuestionCard: View {
    let index: Int
    let text: String
    let value: Int?
    let choose: (Int) -> Void

    private static let values = [-2, -1, 0, 1, 2]
    private static let words = ["Noteikti nē", "Drīzāk nē", "Nezinu", "Drīzāk jā", "Noteikti jā"]
    private static let sizes: [CGFloat] = [44, 36, 30, 36, 44]
    private static let colors: [Color] = [Palette.tomato, Palette.tomato.opacity(0.55), Palette.lemon,
                                          Palette.mint.opacity(0.55), Palette.mint]

    private var selectedSlot: Int? { value.flatMap { Self.values.firstIndex(of: $0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(text).font(.vCardTitle).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { k in dot(k) }
            }
            HStack {
                Text("NĒ").foregroundStyle(Palette.dangerText)
                Spacer()
                Text(selectedSlot.map { Self.words[$0] } ?? " ")
                    .foregroundStyle(Palette.ink)
                    .contentTransition(.opacity)
                    .animation(Motion.standard, value: selectedSlot)
                Spacer()
                Text("JĀ").foregroundStyle(Palette.freshText)
            }
            .font(.vCaption)
            .padding(.horizontal, Space.xs)
            .accessibilityHidden(true)
        }
        .padding(Space.md)
        .sticker(value == nil ? Palette.surface : Palette.bg, radius: Radius.card, shadow: 5)
        .accessibilityElement(children: .contain)
    }

    private func dot(_ k: Int) -> some View {
        let on = selectedSlot == k
        let size = Self.sizes[k]
        return Button { choose(Self.values[k]) } label: {
            Circle()
                .fill(on ? Self.colors[k] : Palette.surface)
                .frame(width: size, height: size)
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
                .background(Circle().fill(Palette.ink).offset(y: on ? 1 : 3))
                .scaleEffect(on ? 1.08 : 1)
                .animation(Motion.pop, value: on)
                .frame(maxWidth: .infinity, minHeight: 54)
                .contentShape(Rectangle())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 2))   // A-06: the dot sinks into its shadow
        .sensoryFeedback(.selection, trigger: on) { _, now in now }
        .accessibilityLabel(Text(Self.words[k]))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("taste.q\(index).\(k)")
    }
}

// MARK: - 13c Waiting

private struct TasteWaitingScreen: View {
    let test: TasteTest
    let people: [Member]
    let revealing: Bool
    let reveal: () -> Void
    let edit: () -> Void
    @Environment(AppModel.self) private var model

    private var answeredIDs: Set<String> { Set(test.answers.map(\.voter)) }
    private var answeredCount: Int { people.filter { answeredIDs.contains($0.userId ?? "-") }.count }
    private var total: Int { max(people.count, answeredIDs.count) }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.sm) {
                TonightIconSticker(systemImage: "hourglass", fill: Palette.lemon, size: 96, tilt: -5, flips: true)
                    .popIn(delay: 0.05)
                    .bob()
                    .padding(.top, Space.lg)
                    .padding(.bottom, Space.sm)
                Text("Gaidām pārējos...").font(.vTitle).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .riseIn(1)
                Text("Atbildējuši \(answeredCount) no \(total)")
                    .font(.vSub).foregroundStyle(Palette.label2).monospacedDigit().rollingNumber()
                    .animation(Motion.standard, value: answeredCount)
                    .riseIn(2)
                    .accessibilityIdentifier("taste.waiting.count")
                ViewThatFits(in: .horizontal) {
                    peopleRow
                    ScrollView(.horizontal, showsIndicators: false) { peopleRow.padding(.horizontal, Space.md) }
                }
                .padding(.vertical, Space.lg)
                Text("Vari rādīt rezultātu jau tagad — AI ņems vērā esošās atbildes.")
                    .font(.vSub).foregroundStyle(Palette.label2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Space.lg)
                    .riseIn(3)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, Space.lg)
        }
        .sensoryFeedback(.selection, trigger: answeredCount)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomActionBar {
                Button(action: reveal) {
                    VButtonLabel(title: revealing ? "Izvēlos vakariņas…" : "Rādīt rezultātu!", systemImage: "sparkles", isLoading: revealing)
                }
                .buttonStyle(.vColored(Palette.grape))
                .disabled(revealing)
                .accessibilityIdentifier("taste.reveal")
                Button(action: edit) { VButtonLabel(title: "Labot manas atbildes") }
                    .buttonStyle(.vSecondary)
                    .disabled(revealing)
                    .accessibilityIdentifier("taste.edit")
            }
        }
    }

    private var peopleRow: some View {
        HStack(alignment: .top, spacing: Space.lg) {
            ForEach(Array(people.enumerated()), id: \.element.id) { i, p in
                person(p).popIn(delay: 0.08 * Double(i))
            }
        }
    }

    private func person(_ p: Member) -> some View {
        let done = answeredIDs.contains(p.userId ?? "-")
        return VStack(spacing: 6) {
            MemberAvatar(initial: p.initial, color: model.color(for: p), size: 72, isActive: done, showsRing: done)
                .animation(Motion.pop, value: done)
            Text(p.displayName).font(.vBody).lineLimit(1)
            Text(done ? "Gatavs!" : "Domā...")
                .font(.vCaption)
                .padding(.horizontal, 12).frame(height: 28)
                .background(done ? Palette.mintSoft : Palette.fill, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
        }
        .frame(minWidth: 84)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(p.displayName): \(done ? "atbildēja" : "vēl nav atbildējis")"))
    }
}

// MARK: - 13d Result

private struct TasteResultScreen: View {
    let test: TasteTest
    let recipe: Recipe?
    let cook: (String) -> Void
    let open: (String) -> Void
    let newTest: () -> Void

    @State private var party = 0

    private var rid: String? { recipe?.id ?? test.resultRecipeId }
    private var title: String { recipe?.title ?? "Jūsu ēdiens" }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollView {
                VStack(spacing: Space.lg) {
                    Text(test.slot == .tonight ? "JŪSU ĒDIENS ŠOVAKAR IR..." : "JŪSU ĒDIENS RĪT IR...")
                        .font(.vSub.weight(.black)).tracking(0.4)
                        .multilineTextAlignment(.center)
                        .riseIn(0)
                    card
                        .rotationEffect(.degrees(-2))
                        .dealIn(0)
                    if let reason = test.resultReason, !reason.isEmpty {
                        reasonCard(reason).riseIn(3)
                    }
                }
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, Space.md)
                .padding(.top, Space.xs)
                .padding(.bottom, Space.lg)
            }
            if party > 0 { ConfettiView().ignoresSafeArea().allowsHitTesting(false) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { actions }
        // The `.success` haptic fires once per test in TasteQuizView.onRevealed (H-06: a second
        // one here doubled it on every live reveal).
        // Once: coming back from the recipe is not a second win.
        .onAppear { if party == 0 { party = 1 } }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 200)
                .overlay { RecipeImage(url: recipe?.imageURL, title: title) }
                .clipped()
            Rectangle().fill(Palette.ink).frame(height: Size.outline)
            VStack(alignment: .leading, spacing: Space.sm) {
                Text(title).font(.vTitle).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Space.xs) {
                    if let recipe {
                        TonightChip(text: RecipeInfo.minutes(recipe.timeTotalMin), systemImage: "clock")
                    }
                    TonightChip(text: Plural.count(test.answers.count, "atbilde", "atbildes"), fill: Palette.grapeSoft)
                }
            }
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface)
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .sticker(radius: Radius.card, shadow: 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("taste.result")
    }

    private func reasonCard(_ reason: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("KĀPĒC TIEŠI ŠIS?").font(.vCaption).tracking(0.4)
            Text(reason).font(.vBody).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sticker(Palette.bg, radius: Radius.card, shadow: 5)
        .accessibilityElement(children: .combine)
    }

    private var actions: some View {
        BottomActionBar(background: Palette.grape) {
            Button { if let rid { cook(rid) } } label: { VButtonLabel(title: "Gatavojam!", systemImage: "flame") }
                .buttonStyle(.vSecondary)
                .breathe()
                .disabled(rid == nil)
                .accessibilityIdentifier("taste.cook")
            HStack(spacing: Space.sm) {
                Button { if let rid { open(rid) } } label: { VButtonLabel(title: "Recepte", systemImage: "book") }
                    .buttonStyle(.vSecondary)
                    .disabled(rid == nil)
                    .accessibilityIdentifier("taste.recipe")
                Button(action: newTest) { VButtonLabel(title: "Jauns tests", systemImage: "arrow.clockwise") }
                    .buttonStyle(.vSecondary)
                    .accessibilityIdentifier("taste.new")
            }
        }
    }
}
