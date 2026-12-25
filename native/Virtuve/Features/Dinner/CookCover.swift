//  CookCover.swift — 05 Gatavošana, framed as levels: "1. līmenis: Sagatavo" prep checklist
//  (05a) → one card per step with progress capsules and a per-step timer that keeps running
//  across steps (05b) → help chat sheet (05c) → "Līmenis pabeigts!" rating (05d).
//  Keeps the screen awake while open; ✕ asks "Pārtraukt gatavošanu?".

import SwiftUI
import UIKit

private enum DinnerCookStage: Hashable { case prep, steps, finish }

/// One running/paused/finished timer, owned by a step. Every step keeps its own timer
/// (several can run at once) and it survives step changes.
private struct DinnerCookTimer: Equatable {
    var stepIndex: Int
    var total: Int
    var text: String
    /// Set while running.
    var endDate: Date?
    /// Seconds left while paused.
    var pausedRemaining: Int
    var finished = false

    var isRunning: Bool { endDate != nil && !finished }

    func remaining(at now: Date) -> Double {
        if finished { return 0 }
        if let endDate { return max(0, endDate.timeIntervalSince(now)) }
        return Double(pausedRemaining)
    }

    static func format(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.up))
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }
}

private struct DinnerChatMessage: Identifiable, Equatable {
    let id = UUID()
    let fromMe: Bool
    let text: String
    var isError = false
}

struct CookCover: View {
    let recipeID: String
    let servings: Int?

    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    @State private var recipe: Recipe?
    @State private var failed = false
    @State private var retrying = false
    @State private var stage: DinnerCookStage = .prep
    @State private var checked: Set<Int> = []
    @State private var stepIndex = 0
    /// Timers by step index.
    @State private var timers: [Int: DinnerCookTimer] = [:]
    @State private var timerFlash: [Int: Int] = [:]
    @State private var showHelp = false
    @State private var confirmExit = false
    @State private var chat: [DinnerChatMessage] = []

    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()
            if let r = current {
                stageView(r)
            } else if failed {
                errorView
            } else {
                loadingView
            }
        }
        .task { await load() }
        .task(id: nextTimerEnd) { await waitForTimer() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            LocalNotifications.cancelTimers()
        }
        .confirmationDialog("Pārtraukt gatavošanu?", isPresented: $confirmExit, titleVisibility: .visible) {
            Button("Pārtraukt", role: .destructive) { router.cover = nil }
            Button("Turpināt", role: .cancel) {}
        } message: {
            Text("Gatavošanas progress netiks saglabāts.")
        }
        .sheet(isPresented: $showHelp) { helpSheet }
    }

    // MARK: loading

    /// The loaded recipe, or the cached one right away (Idejas / Šovakar / plan cache it), so
    /// the cover never opens on an empty page while `load()` runs.
    private var current: Recipe? {
        if let recipe { return recipe }
        if let cached = model.recipeCache[recipeID], cached.isComplete { return cached }
        return nil
    }

    /// First load without a cached recipe: skeleton in the shape of 05a (photo + title + rows).
    private var loadingView: some View {
        VStack(spacing: 0) {
            HStack {
                RoundButton(systemImage: "xmark", accessibilityLabel: "Aizvērt") { router.cover = nil }
                    .accessibilityIdentifier("cook.close")
                Spacer()
            }
            .padding(.horizontal, Space.md)
            .padding(.top, Space.xs)
            VStack(alignment: .leading, spacing: Space.md) {
                HStack(spacing: Space.md) {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Palette.fillStrong)
                        .frame(width: 76, height: 76)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        RoundedRectangle(cornerRadius: 6).fill(Palette.fillStrong).frame(width: 210, height: 24)
                        RoundedRectangle(cornerRadius: 6).fill(Palette.fill).frame(width: 140, height: 14)
                    }
                }
                RoundedRectangle(cornerRadius: 8).fill(Palette.fill).frame(height: 16)
                SkeletonRows(count: 5, rowHeight: Size.rowMin, showsAvatar: true)
            }
            .padding(.horizontal, Space.md)
            .padding(.top, Space.md)
            .accessibilityHidden(true)
            Spacer(minLength: 0)
        }
        .accessibilityIdentifier("cook.loading")
    }

    private func load() async {
        do {
            let r = try await model.recipe(recipeID)
            recipe = r
            failed = false
        } catch {
            if recipe == nil { failed = true }
        }
    }

    private var errorView: some View {
        VStack(spacing: 0) {
            HStack {
                RoundButton(systemImage: "xmark", accessibilityLabel: "Aizvērt") { router.cover = nil }
                    .accessibilityIdentifier("cook.close")
                Spacer()
            }
            .padding(.horizontal, Space.md)
            .padding(.top, Space.xs)
            Spacer()
            EmptyState(title: "Recepte nav pieejama", systemImage: "fork.knife",
                       message: "Iespējams, tā ir dzēsta.", color: Palette.tomato) {
                Button {
                    retrying = true
                    Task { await load(); retrying = false }
                } label: {
                    VButtonLabel(title: "Mēģināt vēlreiz", systemImage: "arrow.clockwise", isLoading: retrying)
                }
                .buttonStyle(.vSecondary)
                Button { router.cover = nil } label: { VButtonLabel(title: "Aizvērt") }
                    .buttonStyle(.vSecondary)
            }
            Spacer()
        }
    }

    @ViewBuilder private func stageView(_ r: Recipe) -> some View {
        switch stage {
        case .prep:
            prepView(r).transition(.slideIn(from: .leading))
        case .steps:
            stepsView(r).transition(.slideIn(from: .trailing))
        case .finish:
            DinnerCookFinishView(recipe: r, onClose: { router.cover = nil })
                .transition(.scale(scale: 0.94).combined(with: .opacity))
        }
    }

    private func factor(_ r: Recipe) -> Double { DinnerRecipeMath.factor(r, portions: servings) }

    private func askExit() {
        Haptics.warning()
        confirmExit = true
    }

    private func header<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: Space.sm) {
            RoundButton(systemImage: "xmark", accessibilityLabel: "Pārtraukt gatavošanu") { askExit() }
                .accessibilityIdentifier("cook.close")
            Spacer(minLength: 0)
            Text(title)
                .font(.vSection)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .rollingNumber()
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.xs)
    }

    // MARK: 05a prep

    private func prepView(_ r: Recipe) -> some View {
        let total = r.ingredients.count
        return VStack(spacing: 0) {
            header("1. līmenis: Sagatavo") { Color.clear.frame(width: Size.minTouch, height: Size.minTouch) }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    HStack(spacing: Space.md) {
                        RecipeImage(url: r.imageURL, title: r.title)
                            .frame(width: 76, height: 76)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
                            .rotationEffect(.degrees(-4))
                            .popIn()
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Saliec visu uz galda!").font(.vTitle).fixedSize(horizontal: false, vertical: true)
                            Text(r.title).font(.vSub).foregroundStyle(Palette.label2).lineLimit(2)
                        }
                        .riseIn(0)
                    }
                    if total > 0 {
                        HStack {
                            Text("Savākts").font(.vBody)
                            Spacer()
                            Text("\(checked.count) / \(total)").font(.vBody).monospacedDigit().rollingNumber()
                        }
                        .padding(.top, Space.xs)
                        .riseIn(1)
                        DinnerProgressBar(value: Double(checked.count) / Double(total), fill: Palette.mint)
                            .riseIn(1)
                        prepList(r)
                    } else {
                        Text("Atzīmē, kas ir, un sāc!").font(.vSub).foregroundStyle(Palette.label2)
                    }
                }
                .padding(.horizontal, Space.md)
                .padding(.top, Space.md)
                .padding(.bottom, Space.lg)
            }
            .scrollIndicators(.hidden)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomActionBar {
                Button { startSteps(r) } label: { VButtonLabel(title: "Sākt gatavot!", systemImage: "flame") }
                    .buttonStyle(.vPrimary)
                    .accessibilityIdentifier("cook.start")
                    .breathe()
            }
        }
    }

    private func prepList(_ r: Recipe) -> some View {
        let f = factor(r)
        return VStack(spacing: 0) {
            ForEach(Array(r.ingredients.enumerated()), id: \.offset) { i, ing in
                if i > 0 { DashedDivider() }
                prepRow(ing, index: i, factor: f)
                    .riseIn(i + 2)
            }
        }
        .sticker(radius: Radius.group)
    }

    private func prepRow(_ ing: RecipeIngredient, index i: Int, factor f: Double) -> some View {
        let on = checked.contains(i)
        return Button {
            withAnimation(Motion.fill) {
                if on { checked.remove(i) } else { checked.insert(i) }
            }
        } label: {
            HStack(spacing: Space.sm) {
                ChunkyCheckbox(isOn: on, size: 32)
                Text(ing.name.capitalizedFirst)
                    .font(.vBody)
                    .strikethrough(on)
                    .foregroundStyle(on ? Palette.label3 : Palette.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: Space.xs)
                Text(Quantity.scale(ing.qty, by: f))
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
                    .multilineTextAlignment(.trailing)
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.xs)
            .frame(minHeight: Size.rowMin)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("cook.prep.\(i)")
    }

    private func startSteps(_ r: Recipe) {
        withAnimation(Motion.standard) {
            if r.steps.isEmpty {
                stage = .finish
            } else {
                stepIndex = 0
                stage = .steps
            }
        }
    }

    // MARK: 05b steps

    private func stepsView(_ r: Recipe) -> some View {
        VStack(spacing: 0) {
            header("\(stepIndex + 1). solis no \(r.steps.count)") {
                RoundButton(systemImage: "questionmark", accessibilityLabel: "Palīdzība", fill: Palette.grape) { showHelp = true }
                    .accessibilityIdentifier("cook.help")
            }
            progressCapsules(count: r.steps.count)
            otherStepTimers
            TabView(selection: $stepIndex) {
                ForEach(Array(r.steps.enumerated()), id: \.offset) { i, step in
                    ScrollView {
                        stepPage(r, step: step, index: i)
                            .padding(.horizontal, Space.md)
                            .padding(.top, Space.md)
                            .padding(.bottom, Space.lg)
                    }
                    .scrollIndicators(.hidden)
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { stepButtons(r) }
    }

    /// Timers of OTHER steps, in their own row below the progress capsules (never over them):
    /// "⏱ 5:42 · 1. solis"; tap to jump back to that step.
    private var otherTimers: [DinnerCookTimer] {
        timers.values.filter { $0.stepIndex != stepIndex }.sorted { $0.stepIndex < $1.stepIndex }
    }

    @ViewBuilder private var otherStepTimers: some View {
        if !otherTimers.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.xs) {
                    ForEach(otherTimers, id: \.stepIndex) { t in
                        otherTimerPill(t)
                    }
                }
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.xxs)
            }
            .padding(.top, Space.xs)
            .transition(.opacity)
        }
    }

    private func otherTimerPill(_ t: DinnerCookTimer) -> some View {
        Button {
            withAnimation(Motion.standard) { stepIndex = t.stepIndex }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "timer").font(.system(size: 13, weight: .black))
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(t.finished ? "Gatavs!" : DinnerCookTimer.format(t.remaining(at: ctx.date)))
                        .monospacedDigit()
                }
                Text("· \(t.stepIndex + 1). solis").foregroundStyle(Palette.label2)
            }
            .font(.vSub)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(t.finished ? Palette.lemon : Palette.saffronSoft, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
        }
        .buttonStyle(ChunkyPressStyle(shadow: 2))
        .accessibilityLabel(Text("Taimeris \(t.stepIndex + 1). solim"))
        .accessibilityIdentifier("cook.timer.other.\(t.stepIndex)")
    }

    private func progressCapsules(count: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i <= stepIndex ? Palette.accent : Palette.surface)
                    .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
                    .frame(height: 12)
            }
        }
        .animation(Motion.fill, value: stepIndex)
        .padding(.horizontal, Space.md)
        .padding(.top, Space.sm)
        .accessibilityElement()
        .accessibilityLabel(Text("\(stepIndex + 1). solis no \(count)"))
    }

    private func stepPage(_ r: Recipe, step: RecipeStep, index: Int) -> some View {
        let text = step.cleanText
        let used = DinnerRecipeMath.ingredients(r, in: step)
        let f = factor(r)
        return VStack(alignment: .leading, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: Space.md) {
                Text("SOLIS \(index + 1)")
                    .font(.vCaption)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(Palette.accent, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
                Text(text)
                    .font(text.count > 160 ? Font.vCardTitle : Font.vStep)
                    .fixedSize(horizontal: false, vertical: true)
                if !used.isEmpty {
                    // Wraps onto new lines; a chip wider than the card truncates its name.
                    DinnerChipWrap(spacing: Space.xs) {
                        ForEach(Array(used.enumerated()), id: \.offset) { _, ing in
                            ingredientChip(ing, factor: f)
                        }
                    }
                }
            }
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sticker()
            .dealIn()
            if let url = step.imageURL {
                DinnerStepPhoto(url: url, height: 200)
                    .riseIn(1)
            }
            if let minutes = step.effectiveTimerMin {
                timerArea(step: step, index: index, minutes: minutes)
            }
        }
    }

    private func ingredientChip(_ ing: RecipeIngredient, factor f: Double) -> some View {
        let amount = Quantity.scale(ing.qty, by: f)
        let name = Self.chipName(ing.name).capitalizedFirst
        return HStack(spacing: 4) {
            Text(name)
                .lineLimit(1)
                .truncationMode(.tail)
            if !amount.isEmpty {
                Text("· \(amount)")
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .font(.vCaption)
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(ShoppingParse.category(for: ing.name).colors.1, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
        .accessibilityElement(children: .combine)
    }

    /// "Linsēklu «olas» (2 ēd.k. maltu linsēklu + 6 ēd.k. ūdens)" → "Linsēklu «olas»":
    /// parenthesised notes are dropped from the chip (the prep list keeps the full name).
    private static func chipName(_ name: String) -> String {
        var s = name
        while let open = s.firstIndex(of: "("), let close = s[open...].firstIndex(of: ")") {
            s.removeSubrange(open...close)
        }
        let cleaned = s.split(separator: " ").joined(separator: " ").trimmed
        return cleaned.isEmpty ? name.trimmed : cleaned
    }

    @ViewBuilder private func timerArea(step: RecipeStep, index: Int, minutes: Int) -> some View {
        if let t = timers[index] {
            DinnerTimerCard(timer: t, flash: timerFlash[index] ?? 0, onScreen: index == stepIndex,
                            onPause: { pauseTimer(index) },
                            onResume: { resumeTimer(index) },
                            onCancel: { cancelTimer(index) })
                .transition(.scale(scale: 0.95).combined(with: .opacity))
        } else {
            Button { startTimer(step: step, index: index, minutes: minutes) } label: {
                VButtonLabel(title: "Sākt taimeri · \(minutes) min", systemImage: "timer")
            }
            .buttonStyle(.vSecondary)
            .accessibilityIdentifier("cook.timer.start.\(index)")
        }
    }

    private func stepButtons(_ r: Recipe) -> some View {
        let isLast = stepIndex >= r.steps.count - 1
        return BottomActionBar(axis: .horizontal) {
            Button { back() } label: { VButtonLabel(title: "Atpakaļ") }
                .buttonStyle(.vSecondary)
                .frame(width: 120)
                .accessibilityIdentifier("cook.back")
            Button { next(r) } label: {
                VButtonLabel(title: isLast ? "Pabeigt" : "Tālāk", systemImage: isLast ? "checkmark" : "arrow.right")
            }
            .buttonStyle(.vPrimary)
            .accessibilityIdentifier("cook.next")
        }
    }

    private func back() {
        withAnimation(Motion.standard) {
            if stepIndex == 0 { stage = .prep } else { stepIndex -= 1 }
        }
    }

    private func next(_ r: Recipe) {
        withAnimation(Motion.standard) {
            if stepIndex >= r.steps.count - 1 { stage = .finish } else { stepIndex += 1 }
        }
    }

    // MARK: timer (one per step; several may run at once)

    /// End of the running timer that finishes first — drives `waitForTimer`.
    private var nextTimerEnd: Date? {
        timers.values.compactMap { $0.isRunning ? $0.endDate : nil }.min()
    }

    private func startTimer(step: RecipeStep, index: Int, minutes: Int) {
        let total = minutes * 60
        withAnimation(Motion.pop) {
            timers[index] = DinnerCookTimer(stepIndex: index, total: total, text: step.short,
                                            endDate: Date().addingTimeInterval(Double(total)), pausedRemaining: total)
        }
        // The very first timer brings up the permission question; a notification added before the
        // answer is dropped by iOS, so schedule once it is answered.
        Task { if await LocalNotifications.ensurePermission() { rescheduleNotifications() } }
    }

    private func pauseTimer(_ index: Int) {
        guard var t = timers[index], let end = t.endDate else { return }
        t.pausedRemaining = max(1, Int(end.timeIntervalSinceNow.rounded(.up)))
        t.endDate = nil
        timers[index] = t
        rescheduleNotifications()
    }

    private func resumeTimer(_ index: Int) {
        guard var t = timers[index], t.endDate == nil, !t.finished else { return }
        t.endDate = Date().addingTimeInterval(Double(t.pausedRemaining))
        timers[index] = t
        rescheduleNotifications()
    }

    private func cancelTimer(_ index: Int) {
        withAnimation(Motion.standard) { _ = timers.removeValue(forKey: index) }
        rescheduleNotifications()
    }

    /// One notification per running timer, so every one rings while the app is not in front.
    private func rescheduleNotifications() {
        LocalNotifications.cancelTimers()
        guard router.cover != nil else { return }   // cook mode was closed while iOS asked for permission
        for (index, t) in timers where t.isRunning {
            guard let end = t.endDate else { continue }
            LocalNotifications.scheduleTimer(step: index, seconds: max(1, Int(end.timeIntervalSinceNow.rounded(.up))), stepText: t.text)
        }
    }

    /// Fires when the next running timer reaches 0: that step's card flashes + success
    /// haptic.
    private func waitForTimer() async {
        guard let end = nextTimerEnd else { return }
        let seconds = end.timeIntervalSinceNow
        if seconds > 0 {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
        guard !Task.isCancelled else { return }
        let now = Date().addingTimeInterval(0.05)
        var fired = false
        for (index, t) in timers {
            guard t.isRunning, let tEnd = t.endDate, tEnd <= now else { continue }
            var done = t
            done.finished = true
            done.endDate = nil
            done.pausedRemaining = 0
            timers[index] = done
            timerFlash[index, default: 0] += 1
            fired = true
        }
        if fired { Haptics.success() }
    }

    // MARK: 05c help

    private var helpSheet: some View {
        let steps = current?.steps ?? []
        let step = steps.indices.contains(stepIndex) ? steps[stepIndex] : nil
        return DinnerCookHelpSheet(backend: model.backend,
                                   recipeID: current?.id ?? recipeID,
                                   stepNumber: stepIndex + 1,
                                   stepText: step?.short ?? "",
                                   messages: $chat)
            .presentationDetents([.medium, .large])
            .presentationBackground(Palette.bg)
            .presentationCornerRadius(Radius.sheet)
            .virtuveAppearance()
    }
}

// MARK: - Timer card (05b)

private struct DinnerTimerCard: View {
    let timer: DinnerCookTimer
    let flash: Int
    /// The pager keeps the neighbouring steps alive: their rings need not redraw.
    let onScreen: Bool
    let onPause: () -> Void
    let onResume: () -> Void
    let onCancel: () -> Void

    var body: some View {
        // 15 redraws a second: the ring moves under a point per second, so this looks continuous,
        // while every display frame (up to 120/s) for a 40-minute timer only heated the phone.
        TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: !timer.isRunning || !onScreen)) { ctx in
            let left = timer.remaining(at: ctx.date)
            HStack(spacing: Space.md) {
                ring(fraction: timer.total > 0 ? left / Double(timer.total) : 0)
                VStack(alignment: .leading, spacing: 0) {
                    Text(timer.finished ? "GATAVS!" : "TAIMERIS").font(.vCaption).tracking(0.4)
                    Text(DinnerCookTimer.format(left))
                        .font(.vTimer)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.updatesFrequently)
                Spacer(minLength: 0)
                controls
            }
        }
        .padding(Space.md)
        .sticker(timer.finished ? Palette.lemonSoft : Palette.saffronSoft, radius: Radius.group)
        .accessibilityIdentifier("cook.timer")
    }

    private func ring(fraction: Double) -> some View {
        ZStack {
            Circle().fill(Palette.surface)
            Circle().strokeBorder(Palette.ink, lineWidth: Size.outline)
            Circle()
                .trim(from: 0, to: CGFloat(min(max(fraction, 0), 1)))
                .stroke(timer.finished ? Palette.mint : Palette.accent, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(6)
            Image(systemName: timer.finished ? "checkmark" : "stopwatch")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Palette.ink)
        }
        .frame(width: 88, height: 88)
        .phaseAnimator([false, true, false, true, false, true, false], trigger: flash) { view, on in
            view.overlay(Circle().fill(Palette.lemon.opacity(on ? 0.85 : 0)))
        } animation: { _ in .easeInOut(duration: 0.16) }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var controls: some View {
        if timer.finished {
            RoundButton(systemImage: "checkmark", accessibilityLabel: "Aizvērt taimeri", fill: Palette.mint, size: 52, action: onCancel)
                .accessibilityIdentifier("cook.timer.done")
        } else {
            HStack(spacing: Space.xs) {
                if timer.isRunning {
                    RoundButton(systemImage: "pause.fill", accessibilityLabel: "Pauze", size: 52, action: onPause)
                        .accessibilityIdentifier("cook.timer.pause")
                } else {
                    RoundButton(systemImage: "play.fill", accessibilityLabel: "Turpināt", size: 52, action: onResume)
                        .accessibilityIdentifier("cook.timer.resume")
                }
                RoundButton(systemImage: "xmark", accessibilityLabel: "Atcelt taimeri", size: 52, action: onCancel)
                    .accessibilityIdentifier("cook.timer.cancel")
            }
        }
    }
}

// MARK: - 05c help chat

private struct DinnerCookHelpSheet: View {
    let backend: any Backend
    let recipeID: String
    let stepNumber: Int
    let stepText: String
    @Binding var messages: [DinnerChatMessage]

    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var waiting = false
    @FocusState private var focused: Bool

    private let suggestions = ["Mērce sanāca par šķidru", "Kā saprast, ka ir gatavs?", "Ar ko var aizstāt sastāvdaļu?"]

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text("Kas noticis?").font(.vSection).accessibilityAddTraits(.isHeader)
                HStack {
                    Spacer()
                    RoundButton(systemImage: "xmark", accessibilityLabel: "Aizvērt") { dismiss() }
                        .accessibilityIdentifier("cook.help.close")
                }
            }
            .padding(.horizontal, Space.md)
            .padding(.top, Space.lg)
            .padding(.bottom, Space.xs)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.md) {
                        if messages.isEmpty && !waiting { emptyHint }
                        ForEach(messages) { m in
                            bubble(m).id(m.id)
                        }
                        if waiting {
                            typingBubble.id("typing").transition(.opacity)
                        }
                    }
                    .padding(Space.md)
                }
                .scrollIndicators(.hidden)
                .onChange(of: messages.count) { _, _ in
                    if let id = messages.last?.id {
                        withAnimation(Motion.standard) { proxy.scrollTo(id, anchor: .bottom) }
                    }
                }
            }

            inputBar
        }
    }

    private var emptyHint: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("Jautā par šo soli — AI palīdzēs.")
                .font(.vSub)
                .foregroundStyle(Palette.label2)
            FlowLayout(spacing: Space.xs) {
                ForEach(Array(suggestions.enumerated()), id: \.offset) { i, s in
                    Chip(title: s) { send(s) }
                        .accessibilityIdentifier("cook.help.suggestion.\(i)")
                }
            }
        }
        .riseIn(0)
    }

    @ViewBuilder private func bubble(_ m: DinnerChatMessage) -> some View {
        if m.fromMe {
            let shape = UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18,
                                               bottomTrailingRadius: 4, topTrailingRadius: 18, style: .continuous)
            HStack {
                Spacer(minLength: 48)
                Text(m.text)
                    .font(.vBody)
                    .foregroundStyle(Palette.onAccent)
                    .padding(.horizontal, Space.md)
                    .padding(.vertical, Space.sm)
                    .background(Palette.accent, in: shape)
                    .overlay(shape.stroke(Palette.ink, lineWidth: Size.outline))
            }
            .transition(.slideIn(from: .trailing))
        } else {
            HStack(alignment: .bottom, spacing: Space.sm) {
                aiAvatar
                Text(m.text)
                    .font(.vBody)
                    .foregroundStyle(m.isError ? Palette.dangerText : Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Space.md)
                    .padding(.vertical, Space.sm)
                    .background(m.isError ? Palette.tomatoSoft : Palette.surface,
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
                Spacer(minLength: 24)
            }
            .riseIn(0)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("cook.help.answer")
        }
    }

    private var aiAvatar: some View {
        Image(systemName: "sparkles")
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(Palette.ink)
            .frame(width: 40, height: 40)
            .sticker(Palette.grape, radius: 12, shadow: 2)
            .rotationEffect(.degrees(-6))
            .accessibilityHidden(true)
    }

    private var typingBubble: some View {
        HStack(alignment: .bottom, spacing: Space.sm) {
            aiAvatar
            DinnerTypingDots()
                .padding(.horizontal, Space.md)
                .frame(height: 44)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
            Spacer()
        }
    }

    private var inputBar: some View {
        HStack(spacing: Space.sm) {
            TextField("Jautā vēl…", text: $draft)
                .font(.vBody)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit { send(draft) }
                .padding(.horizontal, 18)
                .frame(minHeight: Size.field)
                .background(Palette.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(focused ? Palette.accent : Palette.ink, lineWidth: focused ? 3 : 2))
                .accessibilityIdentifier("cook.help.field")
            Button { send(draft) } label: {
                Image(systemName: "arrow.right")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 54, height: 54)
                    .background(Palette.accent, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
                    .background(Circle().fill(Palette.ink).offset(y: 3))
            }
            .buttonStyle(ChunkyPressStyle(shadow: 3))
            .disabled(draft.trimmed.isEmpty || waiting)
            .opacity(draft.trimmed.isEmpty || waiting ? 0.5 : 1)
            .accessibilityLabel(Text("Sūtīt"))
            .accessibilityIdentifier("cook.help.send")
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.md)
        .background(Palette.bg)
    }

    private func send(_ text: String) {
        let q = text.trimmed
        guard !q.isEmpty, !waiting else { return }
        draft = ""
        withAnimation(Motion.standard) {
            messages.append(DinnerChatMessage(fromMe: true, text: q))
            waiting = true
        }
        let question = stepText.isEmpty ? q : "\(q)\n\n(\(stepNumber). solis: \(stepText))"
        let api = backend
        let rid = recipeID
        Task {
            do {
                let answer = try await api.aiCookHelp(question: question, recipeID: rid)
                withAnimation(Motion.rise) {
                    waiting = false
                    messages.append(DinnerChatMessage(fromMe: false, text: answer))
                }
            } catch {
                withAnimation(Motion.standard) {
                    waiting = false
                    messages.append(DinnerChatMessage(fromMe: false, text: "Neizdevās saņemt atbildi. Pamēģini vēlreiz.", isError: true))
                }
            }
        }
    }
}

// MARK: - 05d finish

private struct DinnerCookFinishView: View {
    let recipe: Recipe
    let onClose: () -> Void

    @Environment(AppModel.self) private var model

    @State private var rating: MealRating?
    @State private var feedback: Set<String> = []
    @State private var note = ""
    @State private var showNote = false
    @State private var markUsed = true
    @State private var usedItems: [InventoryItem] = []
    @State private var saving = false
    @State private var party = 0
    @State private var didAppear = false

    var body: some View {
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        RoundButton(systemImage: "xmark", accessibilityLabel: "Aizvērt", action: onClose)
                            .accessibilityIdentifier("cook.close")
                        Spacer()
                    }
                    .padding(.top, Space.xs)
                    hero
                    ratingTiles.padding(.top, Space.xl)
                    feedbackSection.padding(.top, Space.xl).riseIn(6)
                    noteSection.padding(.top, Space.md).riseIn(7)
                    usedSection.padding(.top, Space.lg).riseIn(8)
                }
                .padding(.horizontal, Space.md)
                .padding(.bottom, Space.lg)
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .bottom, spacing: 0) { saveBar }
        }
        // Confetti on top of everything (bar included), never blocking taps.
        .overlay {
            if party > 0 {
                ConfettiView().id(party).ignoresSafeArea().allowsHitTesting(false)
            }
        }
        // "Super" → confetti + success haptic, whichever way the rating got selected.
        .onChange(of: rating) { old, new in
            guard new == .love, old != .love else { return }
            party += 1
            Haptics.success()
        }
        .onAppear {
            guard !didAppear else { return }
            didAppear = true
            usedItems = model.itemsUsed(by: recipe)
            Haptics.success()
        }
    }

    private var hero: some View {
        VStack(spacing: Space.sm) {
            Image(systemName: "trophy")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(width: 100, height: 100)
                .sticker(Palette.lemon, radius: 32)
                .rotationEffect(.degrees(-8))
                .popIn()
                .accessibilityHidden(true)
            Text("Līmenis pabeigts!")
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.top, Space.sm)
                .accessibilityAddTraits(.isHeader)
                .riseIn(1)
            Text("Kā sanāca? Vērtējums palīdz nākamajām idejām.")
                .font(.vSub)
                .foregroundStyle(Palette.label2)
                .multilineTextAlignment(.center)
                .riseIn(2)
        }
        .frame(maxWidth: .infinity)
    }

    private var ratingTiles: some View {
        HStack(spacing: Space.sm) {
            ForEach(Array(MealRating.allCases.enumerated()), id: \.element) { i, r in
                // Stagger index 3–5: after the trophy (0) and the two texts (1–2).
                ratingTile(r).popIn(delay: Double(i + 3) * Motion.stagger)
            }
        }
    }

    private func ratingTile(_ r: MealRating) -> some View {
        let on = rating == r
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return Button { choose(r) } label: {
            VStack(spacing: Space.sm) {
                Image(systemName: r.symbol)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 58, height: 58)
                    .background(Palette.surface, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
                Text(r.title)
                    .font(.vBody)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 124)
            .background(on ? Self.fill(for: r) : Palette.surface, in: shape)
            .overlay(shape.strokeBorder(Palette.ink, lineWidth: Size.outline))
            .background(shape.fill(Palette.ink).offset(y: on ? 1 : 4))
            .offset(y: on ? 3 : 0)
            .rotationEffect(.degrees(on ? -2 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 4))
        .animation(Motion.pop, value: on)
        // "Super" gets the .success haptic (with confetti) instead, never both.
        .sensoryFeedback(.selection, trigger: on) { _, now in now && r != .love }
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("cook.rating.\(r.rawValue)")
    }

    private var feedbackSection: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("Kas bija?").font(.vSection)
                Text("· nav obligāti").font(.vSub).foregroundStyle(Palette.label2)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            FlowLayout(spacing: Space.xs) {
                ForEach(FeedbackKey.allCases) { k in
                    let on = feedback.contains(k.rawValue)
                    Chip(title: k.title, systemImage: on ? "checkmark" : nil, isSelected: on) {
                        withAnimation(Motion.pop) {
                            if on { feedback.remove(k.rawValue) } else { feedback.insert(k.rawValue) }
                        }
                    }
                    .accessibilityIdentifier("cook.feedback.\(k.rawValue)")
                }
            }
            .padding(.bottom, 3)
        }
    }

    @ViewBuilder private var noteSection: some View {
        if showNote {
            TextField("Piezīme…", text: $note, axis: .vertical)
                .font(.vBody)
                .lineLimit(2...5)
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.sm)
                .frame(minHeight: Size.field)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.field, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
                .transition(.opacity)
                .accessibilityIdentifier("cook.note")
        } else {
            Button {
                withAnimation(Motion.standard) { showNote = true }
            } label: {
                Label("Pievienot piezīmi", systemImage: "plus")
                    .font(.vSub)
                    .foregroundStyle(Palette.ink)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("cook.addNote")
        }
    }

    @ViewBuilder private var usedSection: some View {
        if !usedItems.isEmpty {
            Toggle(isOn: $markUsed) {
                HStack(spacing: Space.sm) {
                    Image(systemName: "leaf")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Palette.freshText)
                        .frame(width: 42, height: 42)
                        .sticker(Palette.mintSoft, radius: 13, shadow: 0)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Atzīmēt kā izlietotu").font(.vBody)
                        Text(usedSummary).font(.vCaption).foregroundStyle(Palette.label2).lineLimit(2)
                    }
                }
            }
            .tint(Palette.mint)
            .padding(Space.md)
            .sticker(radius: Radius.group)
            .sensoryFeedback(.selection, trigger: markUsed)
            .accessibilityIdentifier("cook.markUsed")
        }
    }

    private var usedSummary: String {
        let names = usedItems.map(\.name)
        let shown = names.prefix(3).enumerated().map { i, n in i == 0 ? n.capitalizedFirst : n.lowercased() }
        let rest = names.count - shown.count
        return shown.joined(separator: ", ") + (rest > 0 ? " +\(rest)" : "")
    }

    private var saveBar: some View {
        BottomActionBar {
            Button { save() } label: {
                VButtonLabel(title: "Saglabāt", systemImage: "checkmark", isLoading: saving)
            }
            .buttonStyle(.vPrimary)
            .disabled(rating == nil)
            .allowsHitTesting(!saving)
            .accessibilityIdentifier("cook.save")
        }
    }

    /// Selected tile colour per the design: Super saffron, Normāli sky, Vairs ne tomato.
    private static func fill(for r: MealRating) -> Color {
        switch r {
        case .love: Palette.accent
        case .ok: Palette.sky
        case .never: Palette.tomato
        }
    }

    private func choose(_ r: MealRating) {
        withAnimation(Motion.pop) { rating = r }
    }

    private func save() {
        guard let chosen = rating, !saving else { return }
        saving = true
        let keys = FeedbackKey.allCases.map(\.rawValue).filter { feedback.contains($0) }
        let text = note.trimmed
        let ids = markUsed ? usedItems.map(\.id) : []
        Task {
            // Failure: toast at the TOP of the cover (never over this bar) with "Mēģināt";
            // rating, chips, note and toggle stay as the user left them.
            let ok = await model.finishCooking(recipe, rating: chosen, feedback: keys,
                                               notes: text.isEmpty ? nil : text, markUsedItemIDs: ids,
                                               retry: { save() })
            saving = false
            if ok { onClose() }
        }
    }
}

// MARK: - Chip wrap (05b ingredient chips)

/// Flow layout that wraps chips onto new lines and never lets one run past the edge:
/// a chip wider than the row is proposed the row width (its name then truncates).
private struct DinnerChipWrap: Layout {
    var spacing: CGFloat = Space.xs

    private struct Item { let index: Int; let size: CGSize }
    private struct Row { var items: [Item] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(maxWidth: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.reduce(CGFloat(0)) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.reduce(CGFloat(0)) { max($0, $1.width) }
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(maxWidth: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for item in row.items {
                subviews[item.index].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            var size = subviews[index].sizeThatFits(.unspecified)
            if size.width > maxWidth {
                size = subviews[index].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
                size.width = min(size.width, maxWidth)
            }
            if !row.items.isEmpty, row.width + spacing + size.width > maxWidth {
                rows.append(row)
                row = Row()
            }
            row.width += row.items.isEmpty ? size.width : spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append(Item(index: index, size: size))
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}
