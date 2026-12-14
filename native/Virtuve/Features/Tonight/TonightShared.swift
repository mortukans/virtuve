//  TonightShared.swift — small building blocks shared by the Šovakar area screens
//  (01 Šovakar, 09 Plāns, 12 Švīko, 13 Garšas tests). Everything is prefixed `Tonight…`
//  so it can't collide with other areas.

import SwiftUI

// MARK: - Capsule meta chip ("⏱ 55 min", "✓ Ir 6 no 7", "Jāpērk: citrons")

struct TonightChip: View {
    let text: String
    var systemImage: String? = nil
    var fill: Color = Palette.surface

    var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage).font(.caption.weight(.bold))
            }
            Text(text).lineLimit(1)
        }
        .font(.vCaption)
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 10)
        .frame(minHeight: 28)
        .background(fill, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
    }
}

// MARK: - "Ir 6 no 11" for a recipe against the kitchen

struct TonightHave {
    let have: Int
    let total: Int
    let missing: [String]

    init(_ recipe: Recipe, haveNames: Set<String>) {
        let split = RecipeInfo.split(recipe, haveNames: haveNames)
        have = split.have.count
        total = recipe.ingredients.count
        missing = split.missing.map(\.name)
    }

    var haveText: String { "Ir \(have) no \(total)" }
    var shortText: String { "Ir \(have)/\(total)" }
    var buyText: String? {
        guard let first = missing.first else { return nil }
        return missing.count == 1 ? "Jāpērk: \(first.lowercased())" : "Jāpērk: \(first.lowercased()) +\(missing.count - 1)"
    }
}

// MARK: - Daily 12:00 game reminder (01 bell, 12d bell)

enum TonightReminder {
    enum Outcome { case on, off, denied }

    /// Turns the reminder on/off. Asks for permission the first time.
    @MainActor
    static func set(_ on: Bool) async -> Outcome {
        let ok = await LocalNotifications.setGameReminder(on)
        if !ok { return .denied }
        return on ? .on : .off
    }

    static let onText = "Katru dienu 12:00 atgādināsim izvēlēties vakariņas!"
    static let offText = "Atgādinājums izslēgts."
    static let deniedText = "Atļauj paziņojumus iestatījumos"
}

// MARK: - Where tonight's dish came from (01c source tag)

/// Device-local hint written whenever this device sets tonight's dish: `AppModel.setTonightDish`
/// (Idejas composer, vote result, quiz result) and the AI week plan (09b). The plan entry has
/// no "source" field, so a dish with no hint (e.g. set on another phone) shows NO tag rather
/// than a guessed one.
enum TonightDishSource: String {
    case plan, vote, taste, ideas

    var title: String {
        switch self {
        case .plan: "No nedēļas plāna"
        case .vote: "Izvēlēts balsojumā"
        case .taste: "Garšas tests"
        case .ideas: "Ātrās idejas"
        }
    }
    var symbol: String {
        switch self {
        case .plan: "calendar"
        case .vote: "person.2"
        case .taste: "sparkles"
        case .ideas: "bolt.fill"
        }
    }

    private static let key = "virtuve.tonight.source"

    static func remember(_ source: TonightDishSource, recipeID: String, date: String = Day.todayISO) {
        UserDefaults.standard.set("\(date)|\(recipeID)|\(source.rawValue)", forKey: key)
    }

    /// The remembered source for tonight's `recipeID`, or nil when this device doesn't know it.
    static func current(recipeID: String) -> TonightDishSource? {
        guard let raw = UserDefaults.standard.string(forKey: key) else { return nil }
        let parts = raw.split(separator: "|").map(String.init)
        guard parts.count == 3, parts[0] == Day.todayISO, parts[1] == recipeID else { return nil }
        return TonightDishSource(rawValue: parts[2])
    }
}

// MARK: - One day's dinner state (09a rows + 01 week path read the same thing)

enum TonightDayState: Equatable {
    case cooked, eatingOut, notCooking, planned, empty

    /// Cooked (history) wins; otherwise the plan entry's status.
    @MainActor
    static func of(_ iso: String, model: AppModel) -> TonightDayState {
        if model.history.contains(where: { !$0.recipeId.isEmpty && $0.cookedOn.hasPrefix(iso) }) { return .cooked }
        guard let e = model.planEntry(iso) else { return .empty }
        if e.status == .eating_out { return .eatingOut }
        if e.status == .not_cooking { return .notCooking }
        return e.hasRecipe ? .planned : .empty
    }

    var symbol: String {
        switch self {
        case .cooked: "star.fill"
        case .eatingOut: "figure.walk"
        case .notCooking: "nosign"
        case .planned: "fork.knife"
        case .empty: "plus"
        }
    }
}

// MARK: - Coloured icon sticker (tilted square tile with an SF Symbol)

struct TonightIconSticker: View {
    let systemImage: String
    var fill: Color = Palette.surface
    var size: CGFloat = 48
    var tilt: Double = -4
    var iconColor: Color = Palette.ink
    /// Flip the symbol 180° every 3 s (13c hourglass). Off with Reduce Motion.
    var flips = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.42, weight: .bold))
            .foregroundStyle(iconColor)
            .modifier(TonightFlipLoop(isActive: flips))
            .frame(width: size, height: size)
            .sticker(fill, radius: size * 0.32, shadow: size >= 60 ? 4 : 3)
            .rotationEffect(.degrees(tilt))
            .accessibilityHidden(true)
    }
}

/// Holds 2.5 s, then turns the symbol over (0.5 s) — 180° every 3 s, 360° per cycle so the
/// loop restarts seamlessly. Only the symbol turns; the sticker and its shadow stay put.
private struct TonightFlipLoop: ViewModifier {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce

    func body(content: Content) -> some View {
        if reduce || !isActive {
            content
        } else {
            content.keyframeAnimator(initialValue: 0.0, repeating: true) { view, angle in
                view.rotationEffect(.degrees(angle))
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(0, duration: 2.5)
                    CubicKeyframe(180, duration: 0.5)
                    LinearKeyframe(180, duration: 2.5)
                    CubicKeyframe(360, duration: 0.5)
                }
            }
        }
    }
}

// MARK: - Progress bar (Sākuma uzdevumi)

struct TonightProgressBar: View {
    let fraction: Double
    var fill: Color = Palette.lemon
    var height: CGFloat = 16

    var body: some View {
        Capsule()
            .fill(Palette.surface)
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    Capsule().fill(fill)
                        .frame(width: max(0, min(1, fraction)) * geo.size.width)
                }
            }
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
            .frame(height: height)
            .animation(Motion.fill, value: fraction)
            .accessibilityHidden(true)
    }
}

// MARK: - Plan day helpers (09a + 01 week path)

enum TonightWeek {
    /// Monday … Sunday of the current week.
    static func currentWeekDays() -> [Date] {
        let now = Day.now()
        let start = Day.calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? Day.calendar.startOfDay(for: now)
        return (0..<7).compactMap { Day.calendar.date(byAdding: .day, value: $0, to: start) }
    }

    /// Today and the next 6 days.
    static func nextSevenDays() -> [Date] {
        let today = Day.calendar.startOfDay(for: Day.now())
        return (0..<7).compactMap { Day.calendar.date(byAdding: .day, value: $0, to: today) }
    }
}
