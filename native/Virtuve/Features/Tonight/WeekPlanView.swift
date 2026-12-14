//  WeekPlanView.swift — 09a Šī nedēļa (week plan) + 09b "Saplānot ar AI" sheet.
//  Spec: specs/09-Plans.md, mockups v2-09a-Plans, v2-09b-Plans-AI.
//  Rows: today first, then the next 6 days. Day menu (⋯): Skatīt recepti · Ēdam ārpus mājas ·
//  Negatavojam · Notīrīt. Wishes "Ko gribam apēst?" feed the AI planner.

import SwiftUI

struct WeekPlanView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var showAISheet = false
    @State private var planning = false
    /// Day ISO → order in which an empty day fills during an AI plan run (09b dealIn stagger).
    @State private var fillOrder: [String: Int] = [:]

    private var days: [Date] { TonightWeek.nextSevenDays() }
    private var plannedCount: Int { days.filter { model.planEntry(Day.iso($0))?.hasRecipe == true }.count }
    private var isEmptyWeek: Bool {
        days.allSatisfy { d in
            let e = model.planEntry(Day.iso(d))
            return e == nil || (e?.hasRecipe == false && e?.status != .eating_out && e?.status != .not_cooking)
        }
    }

    // The system nav bar is hidden: a custom bar (back · "Saplānot ar AI") is pinned on a solid
    // cream background and the one large title scrolls under it. The bar slides in with the
    // page, so no inline title ever overlaps the previous screen's title (fix 13, 14).
    // Edge swipe-back keeps working (App/SwipeBack.swift).
    var body: some View {
        content
            .background(Palette.bg.ignoresSafeArea())
            .safeAreaInset(edge: .top, spacing: 0) { topBar }
            .navigationTitle("Šī nedēļa")
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showAISheet) {
                WeekPlanAISheet { days in
                    showAISheet = false
                    runPlan(days)
                }
                .presentationDetents([.medium, .large])
                .presentationCornerRadius(Radius.sheet)
                .presentationBackground(Palette.bg)
                .virtuveAppearance()
            }
    }

    @ViewBuilder private var content: some View {
        if model.household == nil {
            NoHouseholdView(color: Palette.accent)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header.riseIn(0)
                    stateBody
                }
                .padding(.bottom, Space.xxl)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await model.refreshAll() }
        }
    }

    private var topBar: some View {
        HStack(spacing: Space.sm) {
            RoundButton(systemImage: "chevron.left", accessibilityLabel: "Atpakaļ", size: 42) { dismiss() }
                .accessibilityIdentifier("plan.back")
            Spacer(minLength: Space.sm)
            planButton
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.xxs)
        .padding(.bottom, Space.xs)
        .frame(maxWidth: .infinity)
        .background(Palette.bg.ignoresSafeArea(edges: .top))
    }

    private var planButton: some View {
        Button { showAISheet = true } label: {
            HStack(spacing: 6) {
                if planning { ProgressView().tint(Palette.ink) } else { Image(systemName: "sparkles") }
                Text(planning ? "Plānoju…" : "Saplānot ar AI")
            }
            .font(.vSub)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(Palette.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
            .background(Capsule().fill(Palette.ink).offset(y: 3))
            .frame(minHeight: Size.minTouch)
            .contentShape(Capsule())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 3))
        .disabled(planning || model.household == nil)
        .accessibilityIdentifier("plan.ai")
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Šī nedēļa").font(.vLargeTitle).accessibilityAddTraits(.isHeader)
                Text(rangeText).font(.vSub).foregroundStyle(Palette.label2)
            }
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                Image(systemName: "star.fill").foregroundStyle(Palette.freshText)
                Text("\(plannedCount) no 7").monospacedDigit().rollingNumber()
                    .animation(Motion.standard, value: plannedCount)
            }
            .font(.vSub)
            .padding(.horizontal, 12).frame(height: 34)
            .background(Palette.mintSoft, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("\(plannedCount) no 7 saplānotas"))
        }
        .padding(.horizontal, Space.lg)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.md)
    }

    private var rangeText: String {
        guard let first = days.first, let last = days.last else { return "" }
        return Day.range(from: first, to: last)
    }

    @ViewBuilder private var stateBody: some View {
        if model.loadState == .failed {
            ErrorState { Task { await model.refreshAll() } }
                .frame(maxWidth: .infinity)
                .padding(.top, Space.xl)
        } else if model.loadState != .loaded && model.plan.isEmpty {
            // Day-row shaped placeholders (badge + two lines), never an empty page.
            SkeletonRows(count: 7, rowHeight: 72, showsAvatar: true)
                .padding(.horizontal, Space.md)
                .riseIn(1)
        } else {
            TonightDishSection()
                .padding(.horizontal, Space.md)
                .padding(.bottom, Space.lg)
            daysGroup
            if isEmptyWeek && !planning { emptyHint }
            WeekPlanWishes()
                .padding(.top, Space.lg)
        }
    }

    /// Rows 1–7 rise in one by one (S-09a-1). Motion.swift caps the fade delay (fix 12/26), so the
    /// rows are visible from the first frames of the push and only the bounce is staggered.
    private var daysGroup: some View {
        StickerGroup {
            ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                if i > 0 { DashedDivider() }
                WeekPlanDayRow(date: d, index: i, isPlanning: planning, fillOrder: fillOrder[Day.iso(d)])
                    .riseIn(i + 1)
            }
        }
    }

    private var emptyHint: some View {
        HStack(spacing: Space.sm) {
            TonightIconSticker(systemImage: "sparkles", fill: Palette.grape, size: 40)
            Text("Ļauj AI saplānot nedēļu — pieskaries \(Text("Saplānot").fontWeight(.black)).")
                .font(.vSub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sticker(Palette.grapeSoft, radius: Radius.group, shadow: 3)
        .padding(.horizontal, Space.md)
        .padding(.top, Space.lg)
    }

    private func runPlan(_ count: Int) {
        guard !planning else { return }
        // Only the days that are empty now fill in (dealIn, one after another) — fix list #1.
        let emptyDays = days.map { Day.iso($0) }.filter { iso in
            guard let e = model.planEntry(iso) else { return true }
            return !(e.hasRecipe || e.status == .eating_out || e.status == .not_cooking)
        }
        var order: [String: Int] = [:]
        for (i, iso) in emptyDays.enumerated() { order[iso] = i }
        fillOrder = order
        planning = true
        Task {
            // Let the sheet slide away first so the skeleton → title fill is visible.
            try? await Task.sleep(nanoseconds: 250_000_000)
            let tonightBefore = model.tonightRecipeID
            // Free (undecided) days in today…+6, to explain a short plan honestly.
            let free = (0..<7).filter { d in
                guard let e = model.planEntry(Day.isoPlus(d)) else { return true }
                return !(e.hasRecipe || e.status == .eating_out || e.status == .not_cooking)
            }.count
            let n = await model.planWeek(days: count)
            // The AI filled an empty tonight → 01c tag "No nedēļas plāna".
            if tonightBefore == nil, let rid = model.tonightRecipeID {
                TonightDishSource.remember(.plan, recipeID: rid)
            }
            withAnimation(Motion.deal) { planning = false }
            if let n {
                Haptics.success()
                if n == 0 && free == 0 {
                    model.toast("Visas dienas jau ir saplānotas", systemImage: "calendar")
                } else if n >= count {
                    model.toast("Saplānotas \(n) vakariņas", systemImage: "sparkles")
                } else if n == free {
                    // Fewer free days than asked: the decided days were left as they are.
                    model.toast("Saplānotas \(n) vakariņas — pārējās dienas jau ir izlemtas", systemImage: "calendar")
                } else {
                    model.toast("Saplānotas \(n) no \(count) vakariņām", actionTitle: "Vēl") { runPlan(count - n) }
                }
            }
        }
    }
}

// MARK: - Day row

private struct WeekPlanDayRow: View {
    let date: Date
    let index: Int
    let isPlanning: Bool
    /// Set for days that were empty when the AI plan started: their title deals in (09b).
    var fillOrder: Int? = nil
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var showActions = false

    private var iso: String { Day.iso(date) }
    private var entry: PlanEntry? { model.planEntry(iso) }
    private var isToday: Bool { index == 0 }
    private var isSet: Bool {
        guard let e = entry else { return false }
        return e.hasRecipe || e.status == .eating_out || e.status == .not_cooking
    }
    private var dayName: String { isToday ? "Šodien" : Day.weekday(date).capitalizedFirst }

    var body: some View {
        HStack(spacing: Space.sm) {
            badge
            content
                .frame(maxWidth: .infinity, alignment: .leading)
            menu {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .black))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("\(dayName): darbības"))
            .accessibilityIdentifier("plan.menu.\(iso)")
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .frame(minHeight: 72)
        .confirmationDialog(dayName, isPresented: $showActions, titleVisibility: .visible) {
            if let rid = entry?.recipeId, entry?.hasRecipe == true {
                Button("Skatīt recepti") { router.push(.recipe(id: rid)) }
            }
            Button("Ēdam ārpus mājas") { set(.eatingOut) }
            Button("Negatavojam") { set(.notCooking) }
            if isSet {
                Button("Notīrīt", role: .destructive) { set(.clear) }
            }
            Button("Atcelt", role: .cancel) {}
        }
        .sensoryFeedback(.selection, trigger: entry?.status)
    }

    private var badge: some View {
        VStack(spacing: 0) {
            Text(Day.weekdayInitial(date)).font(.system(size: 13, weight: .heavy, design: .rounded))
            Text("\(Day.dayNumber(date))").font(.system(size: 20, weight: .black, design: .rounded)).monospacedDigit()
        }
        .foregroundStyle(Palette.ink)
        .frame(width: 48, height: 54)
        .sticker(isToday ? Palette.accent : Palette.surface, radius: 14, shadow: isToday ? 3 : 0)
        .pulseRing(color: Palette.accent, isActive: isToday)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(dayName), \(Day.dayMonth(date))"))
    }

    /// The day's cooked meal (history) — same rule as the 01 week path (`TonightDayState`).
    private var cookedEntry: MealHistoryEntry? {
        let day = model.history.filter { !$0.recipeId.isEmpty && $0.cookedOn.hasPrefix(iso) }
        return day.first { $0.recipeId == entry?.recipeId } ?? day.first
    }

    @ViewBuilder private var content: some View {
        if let h = cookedEntry {
            Button { router.push(.recipe(id: h.recipeId)) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        caption
                        Label("Pagatavots", systemImage: "star.fill")
                            .font(.vCaption)
                            .foregroundStyle(Palette.freshText)
                    }
                    Text(h.recipeTitle.isEmpty ? (entry?.recipeTitle ?? "Recepte") : h.recipeTitle)
                        .font(.vBody).foregroundStyle(Palette.ink)
                        .lineLimit(2).multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("plan.day.\(iso)")
        } else if let e = entry, e.hasRecipe, let rid = e.recipeId {
            planned(e.recipeTitle ?? "Recepte", rid: rid)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
        } else if entry?.status == .eating_out {
            special("figure.walk", "Ēdam ārpus mājas")
        } else if entry?.status == .not_cooking {
            special("nosign", "Negatavojam")
        } else if isPlanning {
            VStack(alignment: .leading, spacing: 6) {
                caption
                RoundedRectangle(cornerRadius: 6).fill(Palette.fillStrong).frame(width: 170, height: 16)
            }
            .redacted(reason: .placeholder)
            .accessibilityLabel(Text("Plāno…"))
        } else {
            VStack(alignment: .leading, spacing: 4) {
                caption
                menu {
                    Label("Izvēlēties", systemImage: "plus")
                        .font(.vSub)
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 14).frame(height: 38)
                        .background(Palette.saffronSoft, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.ink, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
                }
                .accessibilityIdentifier("plan.day.\(iso)")
            }
        }
    }

    /// A planned day. Days filled by the AI run deal in one after another (skeleton → title).
    @ViewBuilder private func planned(_ title: String, rid: String) -> some View {
        if let fillOrder {
            plannedButton(title, rid: rid).dealIn(fillOrder)
        } else {
            plannedButton(title, rid: rid)
        }
    }

    private func plannedButton(_ title: String, rid: String) -> some View {
        Button { router.push(.recipe(id: rid)) } label: {
            VStack(alignment: .leading, spacing: 2) {
                caption
                Text(title).font(.vBody).foregroundStyle(Palette.ink)
                    .lineLimit(2).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("plan.day.\(iso)")
    }

    private var caption: some View {
        Text(dayName).font(.vCaption).foregroundStyle(isToday ? Palette.ink : Palette.label2)
    }

    private func special(_ symbol: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            caption
            Label(text, systemImage: symbol).font(.vBody).foregroundStyle(Palette.label2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("plan.day.\(iso)")
    }

    /// Day actions. A confirmationDialog instead of `Menu`: on iOS 26 a Menu inside these rows
    /// sometimes closed without running the chosen action (seen in a real-device test).
    private func menu<L: View>(@ViewBuilder label: () -> L) -> some View {
        Button { Haptics.selection(); showActions = true } label: { label() }
            .buttonStyle(.plain)

    }

    private func set(_ patch: PlanPatch) {
        Task { await model.setPlan(iso, patch) }
    }
}

// MARK: - Wishes "Ko gribam apēst?"

private struct WeekPlanWishes: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var editing = false
    @FocusState private var focused: Bool

    private let tints: [Color] = [Palette.skySoft, Palette.tomatoSoft, Palette.mintSoft, Palette.lemonSoft, Palette.grapeSoft, Palette.pinkSoft]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("Ko gribam apēst?").font(.vSection).accessibilityAddTraits(.isHeader)
                .padding(.horizontal, Space.xs)
            FlowLayout(spacing: Space.xs) {
                ForEach(Array(model.requests.enumerated()), id: \.element.id) { i, wish in
                    TagChip(title: wish.text.capitalizedFirst, tint: tints[i % tints.count]) {
                        Task { await model.removeWish(wish.id) }
                    }
                    .accessibilityIdentifier("plan.wish.\(wish.text)")
                    .popIn(delay: 0.03 * Double(i))
                }
                addChip
            }
            Text("Vēlmes ņemam vērā, kad AI plāno nedēļu.")
                .font(.vCaption).foregroundStyle(Palette.label2)
                .padding(.horizontal, Space.xs).padding(.top, Space.xxs)
        }
        .padding(.horizontal, Space.md)
    }

    @ViewBuilder private var addChip: some View {
        if editing {
            HStack(spacing: 6) {
                TextField("piem., lazanja", text: $text)
                    .font(.vSub)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(submit)
                    .frame(minWidth: 120, maxWidth: 200)
                    .accessibilityIdentifier("plan.wish.field")
                Button(action: submit) {
                    Image(systemName: "plus").font(.system(size: 14, weight: .black))
                        .frame(width: 28, height: 28)
                        .background(Palette.accent, in: Circle())
                        .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Pievienot vēlmi"))
            }
            .padding(.leading, 14).padding(.trailing, 6)
            .frame(minHeight: Size.chip)
            .background(Palette.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.accent, lineWidth: 3))
            .onChange(of: focused) { _, isFocused in
                if !isFocused && text.trimmed.isEmpty { editing = false }
            }
        } else {
            Button {
                editing = true
                focused = true
            } label: {
                Label("Pievienot", systemImage: "plus")
                    .font(.vSub)
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 15)
                    .frame(minHeight: Size.chip)
                    .background(Palette.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
                    .background(Capsule().fill(Palette.ink).offset(y: 3))
            }
            .buttonStyle(ChunkyPressStyle(shadow: 3))
            .accessibilityIdentifier("plan.wish.add")
        }
    }

    private func submit() {
        let value = text.trimmed
        text = ""
        guard !value.isEmpty else { editing = false; return }
        Task { await model.addWish(value) }
        focused = true
    }
}

// MARK: - 09b "Cik vakariņas plānojam?"

private struct WeekPlanAISheet: View {
    let choose: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: Space.md) {
            TonightIconSticker(systemImage: "sparkles", fill: Palette.grape, size: 76, tilt: -6)
                .popIn(delay: 0.05)
                .bob()
                .padding(.top, Space.xl)
            Text("Cik vakariņas plānojam?").font(.vTitle).multilineTextAlignment(.center)
                .riseIn(1)
            Text("AI ņems vērā virtuvi, vēlmes un gaumi. Izvēlētās dienas nemainīsim.")
                .font(.vSub).foregroundStyle(Palette.label2).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .riseIn(2)
            HStack(spacing: Space.sm) {
                tile(3, "dienas", fill: Palette.surface).popIn(delay: 0.12)
                tile(5, "dienas", fill: Palette.accent).popIn(delay: 0.18)
                tile(7, "visa nedēļa", fill: Palette.surface).popIn(delay: 0.24)
            }
            .padding(.top, Space.xs)
            Button { dismiss() } label: { VButtonLabel(title: "Atcelt") }
                .buttonStyle(.vSecondary)
                .riseIn(4)
                .accessibilityIdentifier("plan.ai.cancel")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.bg)
    }

    private func tile(_ n: Int, _ caption: String, fill: Color) -> some View {
        Button { choose(n) } label: {
            VStack(spacing: 0) {
                Text("\(n)").font(.system(size: 40, weight: .black, design: .rounded))
                Text(caption).font(.vSub).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity, minHeight: 92)
            .sticker(fill, radius: Radius.group, shadow: 5)
        }
        .buttonStyle(ChunkyPressStyle())
        .accessibilityLabel(Text(n == 7 ? "Visu nedēļu" : "\(n) dienas"))
        .accessibilityIdentifier("plan.ai.\(n)")
    }
}
