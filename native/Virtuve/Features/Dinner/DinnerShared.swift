//  DinnerShared.swift — small helpers shared by the Dinner area (02 Ko ēdam?, 03 Balsojums,
//  04 Recepte, 05 Gatavošana). Every type here is prefixed `Dinner` to avoid collisions.

import SwiftUI

// MARK: - Recipe maths

enum DinnerRecipeMath {
    /// Have / missing split. Uses the kitchen (+ staples) names and the server's own `have`
    /// flags; falls back to the recipe's `missing` list when the body has no ingredients.
    static func split(_ r: Recipe, haveNames: Set<String>) -> (have: [RecipeIngredient], missing: [RecipeIngredient]) {
        if r.ingredients.isEmpty { return ([], r.missing) }
        return RecipeInfo.split(r, haveNames: haveNames)
    }

    /// "Jāpērk: krējums" / "Jāpērk: krējums +2"
    static func buyText(_ missing: [RecipeIngredient]) -> String {
        guard let first = missing.first else { return "" }
        return missing.count == 1 ? "Jāpērk: \(first.name)" : "Jāpērk: \(first.name) +\(missing.count - 1)"
    }

    /// Portion factor for `Quantity.scale`.
    static func factor(_ r: Recipe, portions: Int?) -> Double {
        guard let portions, portions > 0 else { return 1 }
        return Double(portions) / Double(max(1, r.servings))
    }

    /// "€1,38 / pers." (estimated cost divided by the recipe's servings).
    static func perPerson(_ r: Recipe) -> String? {
        guard let total = r.estCostEur, total > 0 else { return nil }
        let v = total / Double(max(1, r.servings))
        return "€" + String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",") + " / pers."
    }

    /// Ingredients mentioned in a step's text (stem match on words ≥ 4 letters), max 4.
    static func ingredients(_ r: Recipe, in step: RecipeStep) -> [RecipeIngredient] {
        let text = step.text.folded
        let hits = r.ingredients.filter { ing in
            let words = ing.name.folded.split(whereSeparator: { !$0.isLetter }).map(String.init).filter { $0.count >= 4 }
            return words.contains { w in text.contains(String(w.prefix(max(4, w.count - 2)))) }
        }
        return Array(hits.prefix(4))
    }
}

// MARK: - Meta pill ("⏱ 25 min", "✓ Ir 7 no 8", "🛒 Jāpērk: krējums")

struct DinnerMetaPill: View {
    let systemImage: String
    let text: String
    var fill: Color = Palette.surface

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage).font(.system(size: 12, weight: .black))
            Text(text).lineLimit(1)
        }
        .font(.vCaption)
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 11)
        .frame(height: 30)
        .background(fill, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
        .fixedSize()
    }
}

// MARK: - Progress bar (sticker capsule). Animate changes with `withAnimation(Motion.fill)`.

struct DinnerProgressBar: View {
    let value: Double
    var fill: Color = Palette.accent
    var height: CGFloat = 16

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.surface)
                if value > 0 {
                    Capsule().fill(fill)
                        .frame(width: max(height, geo.size.width * CGFloat(min(max(value, 0), 1))))
                }
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
        .accessibilityElement()
        .accessibilityValue(Text("\(Int((min(max(value, 0), 1) * 100).rounded())) %"))
    }
}

// MARK: - Stamp slam ("Labākā sakritība", "Sakrita!"): scale 2.2 → 1 with pop, fades in.

private struct DinnerStampSlam: ViewModifier {
    let delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown || reduce ? 1 : 2.2)
            .opacity(shown ? 1 : 0)
            .onAppear {
                withAnimation(reduce ? .easeOut(duration: 0.2) : Motion.pop.delay(delay)) { shown = true }
            }
    }
}

extension View {
    /// Rubber-stamp entrance: lands from 2.2× with an overshooting pop (same as Šovakar's "IZLEMTS!").
    func dinnerStampSlam(delay: Double = 0) -> some View { modifier(DinnerStampSlam(delay: delay)) }
}

// MARK: - Typing dots (AI is answering)

struct DinnerTypingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.05, paused: reduce)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(Palette.label3).frame(width: 9, height: 9)
                        .offset(y: reduce ? 0 : CGFloat(sin(t * 6 - Double(i) * 0.9)) * -3)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Raksta…"))
    }
}

// MARK: - Round button with a caption under it (02d "Citas" / "Balsot")

struct DinnerCaptionedRoundButton: View {
    let systemImage: String
    let title: String
    var fill: Color = Palette.surface
    var isLoading = false
    let action: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                RoundButton(systemImage: systemImage, accessibilityLabel: title, fill: fill, size: 58, action: action)
                    .opacity(isLoading ? 0.35 : 1)
                if isLoading { ProgressView().tint(Palette.ink) }
            }
            Text(title).font(.vCaption).foregroundStyle(Palette.ink)
                .accessibilityHidden(true)
        }
        .disabled(isLoading)
    }
}

// MARK: - Latvian helpers

enum DinnerLatvian {
    /// Accusative for first names ("Līva" → "Līvu", "Jānis" → "Jāni", "Edgars" → "Edgaru").
    static func accusative(_ name: String) -> String {
        let n = name.trimmed
        guard n.count > 2, let last = n.last else { return n }
        switch last {
        case "a": return String(n.dropLast()) + "u"
        case "e": return String(n.dropLast()) + "i"
        case "s":
            if n.hasSuffix("is") || n.hasSuffix("us") { return String(n.dropLast()) }
            return String(n.dropLast()) + "u"
        case "š": return String(n.dropLast()) + "u"
        default: return n
        }
    }

    /// "Anna", "Anna un Jānis", "Anna, Jānis un Līva"
    static func list(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " un " + last
    }
}
