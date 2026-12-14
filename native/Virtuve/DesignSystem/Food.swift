//  Food.swift — freshness model + label, category icon, kitchen food row,
//  shopping row, ingredient row.

import SwiftUI

// MARK: - Freshness

/// Shown ONLY when food needs attention. `.fresh` renders nothing.
enum Freshness: Equatable {
    case fresh
    case soon(days: Int)   // 1–2 days left
    case today
    case expired           // "Iespējams bojāts"

    /// Badge fill (timer tag on inventory slots).
    var color: Color {
        switch self {
        case .fresh: Palette.mint
        case .soon: Palette.lemon
        case .today, .expired: Palette.tomato
        }
    }
    /// Text colour on light backgrounds.
    var textColor: Color {
        switch self {
        case .fresh: Palette.freshText
        case .soon: Palette.soonText
        case .today, .expired: Palette.dangerText
        }
    }

    /// Latvian copy. "Rīt" for 1 day, "{n} dienas" for 2+ (String Catalog plural).
    var label: String? {
        switch self {
        case .fresh: nil
        case .soon(let days) where days <= 1: "Rīt"
        case .soon(let days): "\(days) dienas"
        case .today: "Šodien"
        case .expired: "Iespējams bojāts"
        }
    }

    var needsAttention: Bool { self != .fresh }
}

/// Timer tag: ⏱ + word on a coloured pill with ink outline. Never colour alone.
struct FreshnessLabel: View {
    let freshness: Freshness
    var body: some View {
        if let label = freshness.label {
            HStack(spacing: 4) {
                Image(systemName: "timer").font(.caption2.weight(.black))
                Text(label)
            }
            .font(.vCaption)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 8).frame(height: 24)
            .background(freshness.color, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
            .fixedSize()
        }
    }
}

// MARK: - Category

/// Backend raw values (supabase `category` check constraint). Unknown values decode as `.other`.
enum FoodCategory: String, CaseIterable, Identifiable, Codable, Hashable {
    case produce, meat, fish, dairy, bakery, pantry_dry, frozen, drinks, condiments, snacks, leftovers, other
    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = FoodCategory(rawValue: raw) ?? .other
    }

    var title: String {
        switch self {
        case .produce: "Dārzeņi un augļi"
        case .meat: "Gaļa"
        case .fish: "Zivis"
        case .dairy: "Piena produkti"
        case .bakery: "Maize un konditoreja"
        case .pantry_dry: "Graudaugi un sausie produkti"
        case .frozen: "Saldēti produkti"
        case .drinks: "Dzērieni"
        case .condiments: "Mērces un garšvielas"
        case .snacks: "Uzkodas"
        case .leftovers: "Pāri palikušais"
        case .other: "Cits"
        }
    }

    /// Fixed store walking order for the shopping list (08a).
    static let storeOrder: [FoodCategory] = [.produce, .bakery, .meat, .fish, .dairy, .pantry_dry, .frozen, .condiments, .drinks, .snacks, .leftovers, .other]

    /// Default storage place when adding to the kitchen (07c form, "Uz virtuvi" from Pirkumi):
    /// spices/condiments, dry goods, bread → Pieliekamais; frozen → Saldētava; the rest → fridge.
    /// Exhaustive on purpose, so a new category has to pick its place.
    var defaultLocation: StorageLocation {
        switch self {
        case .frozen: .freezer
        case .pantry_dry, .condiments, .snacks, .drinks, .bakery: .pantry
        case .produce, .meat, .fish, .dairy, .leftovers, .other: .fridge
        }
    }

    /// Sticker colours: (icon colour, tile fill).
    var colors: (Color, Color) {
        switch self {
        case .produce: (Palette.mint, Palette.mintSoft)
        case .meat: (Palette.tomato, Palette.tomatoSoft)
        case .fish, .dairy, .drinks: (Palette.sky, Palette.skySoft)
        case .bakery, .pantry_dry: (Palette.accent, Palette.saffronSoft)
        case .snacks, .leftovers: (Palette.soonText, Palette.lemonSoft)
        case .condiments, .frozen, .other: (Palette.grape, Palette.grapeSoft)
        }
    }

    var symbol: String {
        switch self {
        case .produce: "leaf"
        case .meat: "fork.knife"
        case .fish: "fish"
        case .dairy: "drop"
        case .bakery: "birthday.cake"
        case .pantry_dry: "laurel.leading"
        case .frozen: "snowflake"
        case .drinks: "cup.and.saucer"
        case .condiments: "flask"
        case .snacks: "carrot"
        case .leftovers: "takeoutbag.and.cup.and.straw"
        case .other: "shippingbox"
        }
    }
}

struct CategoryIcon: View {
    let category: FoodCategory
    var size: CGFloat = 36
    var body: some View {
        Image(systemName: category.symbol)
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(category.colors.0)
            .frame(width: size, height: size)
            .background(category.colors.1, in: RoundedRectangle(cornerRadius: size * 0.33, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.33, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
            .accessibilityHidden(true)
    }
}

// MARK: - Kitchen row (Virtuve, Home "Jāizlieto drīz")

struct FoodRow: View {
    let name: String
    let category: FoodCategory
    var amount: String? = nil
    var freshness: Freshness = .fresh

    var body: some View {
        HStack(spacing: Space.sm) {
            CategoryIcon(category: category)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.body)
                if let amount, !amount.isEmpty {
                    Text(amount).font(.footnote).foregroundStyle(Palette.label3)
                }
            }
            Spacer(minLength: Space.xs)
            FreshnessLabel(freshness: freshness)
        }
        .frame(minHeight: Size.rowMin - 22)   // + list row insets ≈ 52 pt
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Shopping row (Pirkumi)

struct ShoppingRow: View {
    enum Claim: Equatable { case none, me, member(initial: String, color: Color) }
    let name: String
    var quantity: String? = nil
    var isBought = false
    var claim: Claim = .none
    var isUnavailable = false      // "Nav veikalā"
    var storeMode = false          // bigger rows in "Esmu veikalā"
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: Space.sm) {
            Button(action: onToggle) {
                ChunkyCheckbox(isOn: isBought, size: storeMode ? 40 : 30)
                    .frame(width: Size.minTouch, height: Size.minTouch)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ChunkyPressStyle(shadow: 2))
            // The `.selection` haptic comes from ChunkyCheckbox itself (H-06: no double haptic).
            .accessibilityLabel(isBought ? Text("Atzīmēt kā nenopirktu") : Text("Atzīmēt kā nopirktu"))

            Text(name)
                .font(storeMode ? .vCardTitle : .vBody)
                .strikethrough(isBought)
                .foregroundStyle(isBought ? Palette.label3 : Palette.label)
            Spacer(minLength: Space.xs)
            if let quantity { Text(quantity).font(.subheadline).foregroundStyle(Palette.label3) }
            trailingTag
        }
        .padding(.leading, -10)   // circle's hit area overhangs the row inset
        .frame(minHeight: storeMode ? 44 : 30)
    }

    @ViewBuilder private var trailingTag: some View {
        if isUnavailable {
            Pill(text: "Nav veikalā", fg: Palette.ink, bg: Palette.tomatoSoft)
        } else {
            switch claim {
            case .none: EmptyView()
            case .me: Pill(text: "Paņemšu", fg: Palette.ink, bg: Palette.saffronSoft)
            case .member(let initial, let color):
                HStack(spacing: 5) {
                    MemberAvatar(initial: initial, color: color, size: 22)
                    Text("paņems").font(.footnote).foregroundStyle(Palette.label2)
                }
            }
        }
    }
}

struct Pill: View {
    let text: String
    let fg: Color
    let bg: Color
    var body: some View {
        Text(text).font(.vCaption).foregroundStyle(fg)
            .padding(.horizontal, 9).frame(height: 26)
            .background(bg, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
    }
}

// MARK: - Ingredient row (recipe, cook prep)

struct IngredientRow: View {
    let name: String
    let amount: String
    let isAtHome: Bool
    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: isAtHome ? "checkmark" : "cart")
                .font(.system(size: 14, weight: .black))
                .foregroundStyle(isAtHome ? .white : Palette.ink)
                .frame(width: 28, height: 28)
                .background(isAtHome ? Palette.mint : Palette.lemon, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
                .popIn()   // S-04a-2: the ✓ / 🛒 tick pops in
            Text(name)
            Spacer()
            Text(amount).font(.subheadline).foregroundStyle(Palette.label2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(isAtHome ? Text("Ir mājās") : Text("Jāpērk"))
    }
}

#Preview("Food rows") {
    List {
        Section("Jāizlieto drīz") {
            FoodRow(name: "Spināti", category: .produce, amount: "Mazliet", freshness: .today)
            FoodRow(name: "Biezpiens", category: .dairy, amount: "200 g", freshness: .soon(days: 1))
            FoodRow(name: "Vistas fileja", category: .meat, amount: "~600 g", freshness: .soon(days: 2))
        }
        Section("Dzērieni") {
            ShoppingRow(name: "Ābolu sula", isUnavailable: true) {}
            ShoppingRow(name: "Krējums", quantity: "200 ml", claim: .me) {}
        }
    }
    .virtuveListStyle()
    .virtuveAppearance()
}


/// Chunky square checkbox used in Pirkumi and cook prep. Pops when ticked.
struct ChunkyCheckbox: View {
    let isOn: Bool
    var size: CGFloat = 30
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.33, style: .continuous)
            .fill(isOn ? Palette.mint : Palette.surface)
            .overlay(RoundedRectangle(cornerRadius: size * 0.33, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
            .background(RoundedRectangle(cornerRadius: size * 0.33, style: .continuous).fill(Palette.ink).offset(y: isOn ? 0 : 2))
            .overlay {
                if isOn {
                    Image(systemName: "checkmark").font(.system(size: size * 0.55, weight: .black)).foregroundStyle(.white)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .frame(width: size, height: size)
            .animation(Motion.pop, value: isOn)
            .sensoryFeedback(.selection, trigger: isOn)
    }
}
