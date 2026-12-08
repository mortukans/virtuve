//  KitchenFoodForm.swift — the food form shared by 07c "Jauns produkts" (AddFoodSheet) and
//  07d "Labot" (FoodItemSheet). Mockup v2-07c-Jauns-produkts; spec specs/07-Virtuve.md §07c.
//  Name (auto-focus, autocomplete) · live category guess · storage · expiry chips + date ·
//  Daudzums · Kategorija. Also: KitchenFoodDraft, KitchenExpiry, KitchenFoodCatalog and the
//  small Kitchen-only bits used by several Kitchen files (timer tag, delayed wiggle).

import SwiftUI

// MARK: - Expiry choices

enum KitchenExpiry: String, CaseIterable, Identifiable, Hashable {
    case none, days3, week, twoWeeks, month, custom
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: "Bez termiņa"
        case .days3: "3 dienas"
        case .week: "Nedēļa"
        case .twoWeeks: "2 nedēļas"
        case .month: "Mēnesis"
        case .custom: "Datums…"
        }
    }

    func date(from now: Date, custom: Date) -> Date? {
        let cal = Day.calendar
        switch self {
        case .none: return nil
        case .days3: return cal.date(byAdding: .day, value: 3, to: now)
        case .week: return cal.date(byAdding: .day, value: 7, to: now)
        case .twoWeeks: return cal.date(byAdding: .day, value: 14, to: now)
        case .month: return cal.date(byAdding: .month, value: 1, to: now)
        case .custom: return custom
        }
    }

    /// Sensible default while the user hasn't picked one (meat/fish spoil fast, pantry doesn't).
    static func suggested(for category: FoodCategory) -> KitchenExpiry {
        switch category {
        case .meat, .fish, .bakery, .leftovers: .days3
        case .produce, .dairy: .week
        case .frozen, .pantry_dry, .condiments, .snacks, .drinks, .other: .none
        }
    }
}

// MARK: - Draft

struct KitchenFoodDraft: Equatable {
    var name = ""
    var category: FoodCategory = .other
    var categoryIsManual = false
    var location: StorageLocation = .fridge
    var locationIsManual = false
    var expiry: KitchenExpiry = .none
    var expiryIsManual = false
    var customDate: Date = Day.now()
    var qty = ""

    init() {}

    /// Edit mode: everything counts as chosen, so typing a new name doesn't reshuffle it.
    init(item: InventoryItem) {
        name = item.name
        category = item.category
        categoryIsManual = true
        location = item.location == .staple ? .pantry : item.location
        locationIsManual = true
        expiryIsManual = true
        qty = item.qtyText ?? ""
        if let iso = item.expiresOn, let d = Day.date(iso) {
            expiry = .custom
            customDate = d
        } else {
            expiry = .none
        }
    }

    var cleanName: String { name.trimmed.capitalizedFirst }
    var isValid: Bool { !name.trimmed.isEmpty }
    var expiresOn: String? { expiry.date(from: Day.now(), custom: customDate).map { Day.iso($0) } }
    var freshness: Freshness { FreshnessCalc.status(expiresOn: expiresOn, server: "fresh") }
    private var cleanQty: String? { qty.trimmed.isEmpty ? nil : qty.trimmed }

    /// Live guesses from the name (category → storage → expiry) unless the user chose them.
    mutating func applyGuesses() {
        if !categoryIsManual { category = ShoppingParse.category(for: name) }
        if !locationIsManual { location = category.defaultLocation }
        if !expiryIsManual { expiry = name.trimmed.isEmpty ? .none : KitchenExpiry.suggested(for: category) }
    }

    var asDraft: InventoryDraft {
        InventoryDraft(name: cleanName, category: category, location: location, qtyText: cleanQty, expiresOn: expiresOn)
    }

    var asPatch: InventoryPatch {
        InventoryPatch(name: cleanName, category: category, location: location,
                       qtyText: .some(cleanQty), expiresOn: .some(expiresOn))
    }
}

// MARK: - Autocomplete source

enum KitchenFoodCatalog {
    static let common: [String] = [
        "Piens", "Olas", "Sviests", "Siers", "Biezpiens", "Jogurts", "Kefīrs", "Krējums", "Saldais krējums", "Mocarella", "Feta",
        "Vistas fileja", "Vistas stilbiņi", "Maltā gaļa", "Cūkgaļa", "Liellopu gaļa", "Desa", "Desiņas", "Šķiņķis", "Bekons",
        "Lasis", "Mencas fileja", "Siļķe", "Garneles", "Tuncis",
        "Kartupeļi", "Burkāni", "Sīpoli", "Ķiploki", "Tomāti", "Gurķi", "Paprika", "Kāposti", "Brokoļi", "Spināti", "Salāti",
        "Sēnes", "Cukini", "Ķirbis", "Bietes", "Āboli", "Banāni", "Citroni", "Ogas", "Dilles", "Pētersīļi",
        "Maize", "Rupjmaize", "Tortiljas", "Makaroni", "Spageti", "Rīsi", "Griķi", "Auzu pārslas", "Milti", "Cukurs",
        "Lēcas", "Pupiņas", "Konservēti tomāti", "Tomātu mērce", "Pesto", "Kokosriekstu piens", "Buljons",
        "Pelmeņi", "Zaļie zirnīši", "Saldētas ogas", "Saldējums", "Saldēti dārzeņi",
    ]

    /// Built-in list + names already in this household's inventory.
    static func pool(_ inventory: [InventoryItem]) -> [String] {
        inventory.map(\.name) + common
    }
}

// MARK: - Form

struct KitchenFoodForm: View {
    @Binding var draft: KitchenFoodDraft
    let pool: [String]
    let autoFocus: Bool

    @FocusState private var nameFocused: Bool

    init(draft: Binding<KitchenFoodDraft>, pool: [String], autoFocus: Bool = true) {
        self._draft = draft
        self.pool = pool
        self.autoFocus = autoFocus
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                nameRow
                suggestionRow
                sectionTitle("Kur glabājas?")
                StickerSegmented(options: StorageLocation.shelves.map { ($0, $0.title) }, selection: locationBinding)
                    .padding(.horizontal, Space.md)
                    .accessibilityIdentifier("addFood.location")
                sectionTitle("Derīgs līdz")
                expiryChips
                if draft.expiry == .custom { datePicker }
                expiryResult
                detailsGroup
                Text("Kategoriju nosakām automātiski. Maini, ja nepareizi.")
                    .font(.vCaption)
                    .foregroundStyle(Palette.label2)
                    .padding(.horizontal, Space.lg + 4)
                    .padding(.top, Space.sm)
            }
            .padding(.bottom, Space.xxl)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.bg.ignoresSafeArea())
        .animation(Motion.standard, value: draft.expiry)
        .task {
            guard autoFocus else { return }
            try? await Task.sleep(nanoseconds: 450_000_000)
            nameFocused = true
        }
    }

    // MARK: Bindings

    private var nameBinding: Binding<String> {
        Binding(get: { draft.name }, set: { newValue in
            draft.name = newValue
            withAnimation(Motion.pop) { draft.applyGuesses() }
        })
    }

    private var locationBinding: Binding<StorageLocation> {
        Binding(get: { draft.location }, set: { newValue in
            draft.location = newValue
            draft.locationIsManual = true
        })
    }

    private var categoryBinding: Binding<FoodCategory> {
        Binding(get: { draft.category }, set: { newValue in
            withAnimation(Motion.pop) {
                draft.category = newValue
                draft.categoryIsManual = true
                if !draft.locationIsManual { draft.location = newValue.defaultLocation }
                if !draft.expiryIsManual { draft.expiry = KitchenExpiry.suggested(for: newValue) }
            }
        })
    }

    // MARK: Pieces

    private var nameRow: some View {
        HStack(spacing: Space.sm) {
            CategoryIcon(category: draft.category, size: 62)
                .background(RoundedRectangle(cornerRadius: 62 * 0.33, style: .continuous).fill(Palette.ink).offset(y: 3))
                .popIn()
                .id(draft.category)
            TextField("Produkta nosaukums", text: nameBinding)
                .font(.system(.title3, design: .rounded).weight(.heavy))
                .focused($nameFocused)
                .textInputAutocapitalization(.sentences)
                .submitLabel(.done)
                .padding(.horizontal, 18)
                .frame(minHeight: 62)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(nameFocused ? Palette.accent : Palette.ink, lineWidth: nameFocused ? 3 : Size.outline))
                .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.ink).offset(y: 3))
                .accessibilityLabel("Produkta nosaukums")
                .accessibilityIdentifier("addFood.name")
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.md)
    }

    private var suggestions: [String] {
        let q = draft.name.trimmed.folded
        guard nameFocused, !q.isEmpty else { return [] }
        var seen = Set<String>()
        var out: [String] = []
        for candidate in pool {
            let f = candidate.folded
            guard f != q, !seen.contains(f) else { continue }
            if f.hasPrefix(q) || f.contains(" " + q) {
                seen.insert(f)
                out.append(candidate)
                if out.count == 8 { break }
            }
        }
        return out
    }

    @ViewBuilder private var suggestionRow: some View {
        let items = suggestions
        if !items.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.xs) {
                    ForEach(items, id: \.self) { s in
                        Chip(title: s) { pick(s) }
                            .padding(.vertical, 4)
                            .accessibilityIdentifier("addFood.suggestion.\(s)")
                    }
                }
                .padding(.horizontal, Space.md)
            }
            .padding(.top, Space.sm)
            .transition(.opacity)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.vSection)
            .padding(.horizontal, Space.lg)
            .padding(.top, Space.xl)
            .padding(.bottom, Space.sm)
            .accessibilityAddTraits(.isHeader)
    }

    private var expiryChips: some View {
        FlowLayout(spacing: 10) {
            ForEach(KitchenExpiry.allCases) { option in
                Chip(title: option.title, systemImage: option == .custom ? "calendar" : nil,
                     isSelected: draft.expiry == option) { selectExpiry(option) }
                    .accessibilityIdentifier("addFood.expiry.\(option.rawValue)")
            }
        }
        .padding(.horizontal, Space.md)
    }

    private var datePicker: some View {
        DatePicker("Derīgs līdz", selection: $draft.customDate, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .tint(Palette.mint)
            .environment(\.locale, Locale(identifier: "lv_LV"))
            .padding(Space.xs)
            .sticker(radius: Radius.group)
            .padding(.horizontal, Space.md)
            .padding(.top, Space.md)
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
    }

    private var expiryResult: some View {
        HStack(spacing: Space.xs) {
            if let iso = draft.expiresOn, let date = Day.date(iso) {
                Text("\(Day.dayMonth(date)) ·")
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
                KitchenDaysTag(iso: iso)
                    .popIn()
                    .id(iso)
            } else {
                Text("Bez derīguma termiņa")
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
            }
        }
        .padding(.horizontal, Space.lg)
        .padding(.top, Space.md)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("addFood.expiryResult")
    }

    private var detailsGroup: some View {
        StickerGroup {
            HStack(spacing: Space.sm) {
                Text("Daudzums").font(.vBody)
                Spacer(minLength: Space.sm)
                TextField("piem., 500 g", text: $draft.qty)
                    .font(.vBody)
                    .foregroundStyle(Palette.label2)
                    .multilineTextAlignment(.trailing)
                    .submitLabel(.done)
                    .accessibilityLabel("Daudzums")
                    .accessibilityIdentifier("addFood.qty")
            }
            .padding(.horizontal, Space.md)
            .frame(minHeight: Size.rowMin)
            DashedDivider()
            Menu {
                Picker("Kategorija", selection: categoryBinding) {
                    ForEach(FoodCategory.allCases) { c in
                        Label(c.title, systemImage: c.symbol).tag(c)
                    }
                }
            } label: {
                StickerRow(title: "Kategorija",
                           value: draft.categoryIsManual ? draft.category.title : "\(draft.category.title) · auto")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("addFood.category")
        }
        .padding(.top, Space.xl)
    }

    // MARK: Actions

    private func pick(_ suggestion: String) {
        draft.name = suggestion
        withAnimation(Motion.pop) { draft.applyGuesses() }
        nameFocused = false
        Haptics.selection()
    }

    private func selectExpiry(_ option: KitchenExpiry) {
        withAnimation(Motion.pop) {
            draft.expiry = option
            draft.expiryIsManual = true
        }
    }
}

// MARK: - Small shared Kitchen bits

/// "⏱ 2 dienas" style tag for a date: lemon/tomato when it needs attention, mint otherwise.
struct KitchenDaysTag: View {
    let iso: String

    var body: some View {
        let days = Day.daysFromToday(iso) ?? 0
        let status = FreshnessCalc.status(expiresOn: iso, server: "fresh")
        HStack(spacing: 4) {
            Image(systemName: "timer").font(.caption2.weight(.black))
            Text(text(days))
        }
        .font(.vCaption)
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(status.needsAttention ? status.color : Palette.mintSoft, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
        .fixedSize()
    }

    private func text(_ days: Int) -> String {
        if days < 0 { return "Iespējams bojāts" }
        if days == 0 { return "Šodien" }
        if days == 1 { return "Rīt" }
        return Plural.count(days, "diena", "dienas")
    }
}

/// Short freshness word for tight spots (inventory slots, the "Izglāb!" row).
enum KitchenFreshnessText {
    static func short(_ f: Freshness) -> String {
        switch f {
        case .fresh: ""
        case .today: "šodien"
        case .soon(let d) where d <= 1: "rīt"
        case .soon(let d): "\(d) d."
        case .expired: "bojāts"
        }
    }
}

/// Compact timer tag pinned on top of an inventory slot (v2-07a "⏱ 2 d.").
struct KitchenTimerTag: View {
    let freshness: Freshness

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "timer").font(.caption2.weight(.black))
            Text(KitchenFreshnessText.short(freshness))
        }
        .font(.vCaption)
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 9)
        .frame(height: 26)
        .background(freshness.color, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
        .background(Capsule().fill(Palette.ink).offset(y: 2))
        .fixedSize()
        .accessibilityLabel(freshness.label ?? "")
    }
}

/// Wiggle that starts after a per-index delay so neighbours don't move in sync.
struct KitchenDelayedWiggle: ViewModifier {
    let index: Int
    var isActive: Bool = true
    @State private var started = false

    func body(content: Content) -> some View {
        content
            .wiggle(isActive: isActive && started)
            .task {
                let delay = 300_000_000 + UInt64(max(index, 0) % 7) * 420_000_000
                try? await Task.sleep(nanoseconds: delay)
                started = true
            }
    }
}
