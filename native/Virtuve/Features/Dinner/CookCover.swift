//  CookCover.swift — 05 Gatavošana, framed as levels: "1. līmenis: Sagatavo" prep checklist
//  (05a) → one card per step with progress capsules and a per-step timer that keeps running
//  across steps (05b) → help chat sheet (05c) → "Līmenis pabeigts!" rating (05d).
//  Keeps the screen awake while open; ✕ asks "Pārtraukt gatavošanu?".

import SwiftUI
import UIKit

private enum DinnerCookStage: Hashable { case prep, steps, finish }

/// One running/paused/finished timer, owned by a step. Survives step changes.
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
    @State private var timer: DinnerCookTimer?
    @State private var timerFlash = 0
    @State private var showHelp = false
    @State private var confirmExit = false
    @State private var chat: [DinnerChatMessage] = []

    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()
            if let r = recipe {
                stageView(r)
            } else if failed {
                errorView
            } else {
                ProgressView().controlSize(.large)
            }
        }
        .task { await load() }
        .task(id: timer?.endDate) { await waitForTimer() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            LocalNotifications.cancelTimer()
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
            prepView(r).transition(.move(edge: .leading).combined(with: .opacity))
        case .steps:
            stepsView(r).transition(.move(edge: .trailing).combined(with: .opacity))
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
                        RecipeImage(url: r.imageURL, title: "")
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
                        DinnerProgressBar(value: Double(checked.count) / Double(total), fill: Palette.mint)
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
            otherStepTimer
            progressCapsules(count: r.steps.count)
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

    /// "⏱ 5:42" when a timer runs on another step; tap to jump back to it.
    @ViewBuilder private var otherStepTimer: some View {
        if let t = timer, t.stepIndex != stepIndex {
            Button {
                withAnimation(Motion.standard) { stepIndex = t.stepIndex }
            } label: {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Label(t.finished ? "Gatavs!" : DinnerCookTimer.format(t.remaining(at: ctx.date)), systemImage: "timer")
                        .font(.vSub)
                        .monospacedDigit()
                }
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(t.finished ? Palette.lemon : Palette.saffronSoft, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
            }
            .buttonStyle(ChunkyPressStyle(shadow: 2))
            .padding(.top, Space.xxs)
            .accessibilityLabel(Text("Taimeris \(t.stepIndex + 1). solim"))
            .accessibilityIdentifier("cook.timer.other")
            .transition(.scale.combined(with: .opacity))
        }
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
                    FlowLayout(spacing: Space.xs) {
                        ForEach(Array(used.enumerated()), id: \.offset) { _, ing in
                            ingredientChip(ing, factor: f)
                        }
                    }
                }
            }
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sticker()
            if let url = step.imageURL {
                DinnerStepPhoto(url: url, height: 200)
            }
            if let minutes = step.effectiveTimerMin {
                timerArea(step: step, index: index, minutes: minutes)
            }
        }
    }

    private func ingredientChip(_ ing: RecipeIngredient, factor f: Double) -> some View {
        let amount = Quantity.scale(ing.qty, by: f)
        let label = amount.isEmpty ? ing.name.capitalizedFirst : "\(ing.name.capitalizedFirst) · \(amount)"
        return Text(label)
            .font(.vCaption)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(ShoppingParse.category(for: ing.name).colors.1, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
    }

    @ViewBuilder private func timerArea(step: RecipeStep, index: Int, minutes: Int) -> some View {
        if let t = timer, t.stepIndex == index {
            DinnerTimerCard(timer: t, flash: timerFlash,
                            onPause: pauseTimer, onResume: resumeTimer, onCancel: cancelTimer)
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

    // MARK: timer

    private func startTimer(step: RecipeStep, index: Int, minutes: Int) {
        let total = minutes * 60
        LocalNotifications.cancelTimer()
        LocalNotifications.requestPermissionIfNeeded()
        LocalNotifications.scheduleTimer(seconds: total, stepText: step.short)
        withAnimation(Motion.pop) {
            timer = DinnerCookTimer(stepIndex: index, total: total, text: step.short,
                                    endDate: Date().addingTimeInterval(Double(total)), pausedRemaining: total)
        }
    }

    private func pauseTimer() {
        guard var t = timer, let end = t.endDate else { return }
        t.pausedRemaining = max(1, Int(end.timeIntervalSinceNow.rounded(.up)))
        t.endDate = nil
        timer = t
        LocalNotifications.cancelTimer()
    }

    private func resumeTimer() {
        guard var t = timer, t.endDate == nil, !t.finished else { return }
        t.endDate = Date().addingTimeInterval(Double(t.pausedRemaining))
        timer = t
        LocalNotifications.scheduleTimer(seconds: t.pausedRemaining, stepText: t.text)
    }

    private func cancelTimer() {
        withAnimation(Motion.standard) { timer = nil }
        LocalNotifications.cancelTimer()
    }

    /// Fires when the running timer reaches 0: flash + success haptic (the local
    /// notification scheduled at start covers sound / background).
    private func waitForTimer() async {
        guard let t = timer, let end = t.endDate, !t.finished else { return }
        let seconds = end.timeIntervalSinceNow
        if seconds > 0 {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
        guard !Task.isCancelled, var current = timer, current.endDate == end else { return }
        current.finished = true
        current.endDate = nil
        current.pausedRemaining = 0
        timer = current
        timerFlash += 1
        Haptics.success()
    }

    // MARK: 05c help

    private var helpSheet: some View {
        let steps = recipe?.steps ?? []
        let step = steps.indices.contains(stepIndex) ? steps[stepIndex] : nil
        return DinnerCookHelpSheet(backend: model.backend,
                                   recipeID: recipe?.id ?? recipeID,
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
    let onPause: () -> Void
    let onResume: () -> Void
    let onCancel: () -> Void

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: !timer.isRunning)) { ctx in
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
            .transition(.move(edge: .trailing).combined(with: .opacity))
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
                    feedbackSection.padding(.top, Space.xl)
                    noteSection.padding(.top, Space.md)
                    usedSection.padding(.top, Space.lg)
                }
                .padding(.horizontal, Space.md)
                .padding(.bottom, Space.lg)
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .bottom, spacing: 0) { saveBar }
            if party > 0 {
                ConfettiView().id(party).ignoresSafeArea()
            }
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
                .popIn(delay: 0.1)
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
                ratingTile(r).popIn(delay: 0.25 + Double(i) * 0.08)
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
            .background(on ? Palette.accent : Palette.surface, in: shape)
            .overlay(shape.strokeBorder(Palette.ink, lineWidth: Size.outline))
            .background(shape.fill(Palette.ink).offset(y: on ? 1 : 4))
            .offset(y: on ? 3 : 0)
            .rotationEffect(.degrees(on ? -2 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(Motion.pop, value: on)
        .sensoryFeedback(.selection, trigger: on) { _, now in now }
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
            .disabled(rating == nil || saving)
            .accessibilityIdentifier("cook.save")
        }
    }

    private func choose(_ r: MealRating) {
        withAnimation(Motion.pop) { rating = r }
        if r == .love {
            party += 1
            Haptics.success()
        }
    }

    private func save() {
        guard let chosen = rating, !saving else { return }
        saving = true
        let keys = FeedbackKey.allCases.map(\.rawValue).filter { feedback.contains($0) }
        let text = note.trimmed
        let ids = markUsed ? usedItems.map(\.id) : []
        Task {
            let ok = await model.finishCooking(recipe, rating: chosen, feedback: keys,
                                               notes: text.isEmpty ? nil : text, markUsedItemIDs: ids)
            saving = false
            if ok { onClose() }
        }
    }
}
