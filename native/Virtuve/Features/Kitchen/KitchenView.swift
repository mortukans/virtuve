//  KitchenView.swift — 07 Virtuve (tab 3 root): 07a inventory, 07b shelf filter, 07f empty.
//  The V2 mockups win over spec 07 (v2-07a, v2-07b, v2-07f): ScreenHeader + mint "+",
//  filter chips with counts, the "Izglāb {n} produktus!" challenge card, 3-column inventory
//  slot grid per shelf, "Vienmēr mājās" row. Swipe actions live in the item sheet (07d) and a
//  context menu on each slot.

import SwiftUI

private enum KitchenFilter: Hashable {
    case all
    case shelf(StorageLocation)
}

struct KitchenView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    @State private var filter: KitchenFilter = .all
    /// Views born while this is true get the staggered entrance; it closes ~1 s after the
    /// inventory first shows, so lazy slots scrolled into view later don't replay it (A-05).
    @State private var entranceOpen = true
    /// Inventory ids already seen. A slot whose id isn't in here is a fresh add → pop + sparkle.
    @State private var knownIDs: Set<String>?

    var body: some View {
        Group {
            if model.household == nil && model.isLoadingHousehold {
                // Household still being selected: slot-shaped placeholders, not 10g.
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header
                        KitchenLoadingGrid()
                    }
                }
                .scrollDisabled(true)
            } else if model.household == nil {
                NoHouseholdView(color: Palette.mint)
            } else {
                content
            }
        }
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle("Virtuve")
        .toolbar(.hidden, for: .navigationBar)
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                filterRow
                    .modifier(KitchenEntrance(entranceOpen ? .rise(0) : .still))
                main
            }
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .refreshable { await model.refreshAll() }
        .animation(Motion.standard, value: filter)
        .animation(Motion.standard, value: model.kitchenItems.map(\.id))
        .task(id: model.kitchenItems.isEmpty) {
            guard !model.kitchenItems.isEmpty, entranceOpen else { return }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            entranceOpen = false
        }
        .onChange(of: model.kitchenItems.map(\.id), initial: true) { _, _ in noteInventory() }
        .onChange(of: model.loadState) { _, _ in noteInventory() }
    }

    /// Remembers which ids exist; new ones stay "fresh" long enough for the sparkle to play.
    private func noteInventory() {
        let ids = Set(model.kitchenItems.map(\.id))
        guard let known = knownIDs else {
            if model.loadState == .loaded || !ids.isEmpty { knownIDs = ids }
            return
        }
        if known.isEmpty && ids.count > 1 {
            knownIDs = ids
            return
        }
        let added = ids.subtracting(known)
        guard !added.isEmpty else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            knownIDs?.formUnion(added)
        }
    }

    // MARK: Header + filters

    private var header: some View {
        ScreenHeader(title: "Virtuve") {
            RoundButton(systemImage: "plus", accessibilityLabel: "Pievienot produktu", fill: Palette.mint, size: 50) {
                router.present(.addFood)
            }
            .accessibilityIdentifier("kitchen.add")
        }
    }

    private var filterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.xs) {
                KitchenFilterChip(title: "Visi \(model.kitchenItems.count)", isSelected: filter == .all) {
                    select(.all)
                }
                .accessibilityIdentifier("kitchen.filter.all")
                ForEach(StorageLocation.shelves) { shelf in
                    KitchenFilterChip(title: "\(shelf.title) \(items(in: shelf).count)", isSelected: filter == .shelf(shelf)) {
                        select(.shelf(shelf))
                    }
                    .accessibilityIdentifier("kitchen.filter.\(shelf.rawValue)")
                }
            }
            .padding(.horizontal, Space.md)
            .padding(.top, 2)
            .padding(.bottom, 6)
        }
        .padding(.bottom, Space.sm)
    }

    // MARK: Main

    @ViewBuilder private var main: some View {
        if model.kitchenItems.isEmpty {
            if model.loadState == .failed {
                ErrorState { Task { await model.refreshAll() } }
                    .frame(maxWidth: .infinity)
                    .padding(.top, Space.xxl)
            } else if model.loadState != .loaded {
                KitchenLoadingGrid()
            } else {
                emptyKitchen
            }
        } else {
            inventoryBody
        }
    }

    @ViewBuilder private var inventoryBody: some View {
        if filter == .all && !model.expiringSoon.isEmpty {
            KitchenRescueCard(items: model.expiringSoon,
                              onTapItem: { router.present(.foodItem(id: $0.id)) },
                              onCompose: { router.present(.composer(ComposerSeed(preferExpiring: true))) })
                .modifier(KitchenEntrance(entranceOpen ? .rise(1) : .still))
                .padding(.top, Space.xs)
        }
        let shelves = visibleShelves
        if shelves.isEmpty {
            emptyShelf
        } else {
            let starts = shelfStarts(shelves)
            let wiggling = wigglingSlotIDs(shelves)
            ForEach(Array(shelves.enumerated()), id: \.element.id) { i, shelf in
                shelfSection(shelf, start: starts[i], wiggling: wiggling)
            }
        }
        if filter == .all {
            staplesRow
                .modifier(KitchenEntrance(entranceOpen ? .rise(10) : .still))
        }
    }

    private func shelfSection(_ shelf: StorageLocation, start: Int, wiggling: [String]) -> some View {
        let list = items(in: shelf)
        return VStack(alignment: .leading, spacing: Space.sm) {
            Text(shelf.title)
                .font(.vSection)
                .padding(.horizontal, Space.lg)
                .accessibilityAddTraits(.isHeader)
                .modifier(KitchenEntrance(entranceOpen ? .rise(min(start + 3, 9)) : .still))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3), spacing: 24) {
                ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
                    slot(item, index: start + index, wiggleIndex: wiggling.firstIndex(of: item.id))
                }
            }
            .padding(.horizontal, Space.md)
            .padding(.top, 12)
        }
        .padding(.top, Space.xl)
    }

    /// `index` runs across all visible shelves, so the slots land 4…9 one after another.
    private func slot(_ item: InventoryItem, index: Int, wiggleIndex: Int?) -> some View {
        // A first load into an empty kitchen isn't "adding": only pop when one item appears.
        let isNew = knownIDs.map { known in
            !known.contains(item.id) && !(known.isEmpty && model.kitchenItems.count > 1)
        } ?? false
        let entrance: KitchenEntranceStyle = isNew ? .pop(delay: 0.3) : (entranceOpen ? .rise(min(index + 4, 9)) : .still)
        return Button {
            router.present(.foodItem(id: item.id))
        } label: {
            KitchenSlot(item: item, wiggleIndex: wiggleIndex, stampTag: entrance != .still)
        }
        .buttonStyle(ChunkyPressStyle(shadow: 4))
        .contextMenu {
            Button {
                router.present(.composer(ComposerSeed(focusItemID: item.id, preferExpiring: true)))
            } label: {
                Label("Izmantot šovakar", systemImage: "sparkles")
            }
            Button {
                Task { @MainActor in await model.useUp(item) }
            } label: {
                Label("Izlietots", systemImage: "checkmark")
            }
            Button(role: .destructive) {
                Task { @MainActor in await model.deleteFood(item) }
            } label: {
                Label("Dzēst", systemImage: "trash")
            }
        }
        .accessibilityIdentifier("kitchen.item.\(item.name)")
        .overlay(alignment: .topTrailing) {
            if isNew { KitchenSparkle().offset(x: 4, y: -12) }
        }
        .modifier(KitchenEntrance(entrance))
        // New slots pop in (above); eaten / deleted slots shrink to nothing (07d "Viss apēsts").
        .transition(.asymmetric(insertion: .opacity, removal: .scale.combined(with: .opacity)))
    }

    private var staplesRow: some View {
        NavigationLink(value: Route.staples) {
            HStack(spacing: Space.md) {
                Image(systemName: "house")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 56, height: 56)
                    .sticker(Palette.accent, radius: 18, shadow: 0)
                    .rotationEffect(.degrees(-5))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vienmēr mājās · \(model.staples.count)")
                        .font(.vCardTitle)
                    Text(staplesSummary)
                        .font(.vSub)
                        .foregroundStyle(Palette.label2)
                        .lineLimit(1)
                }
                Spacer(minLength: Space.xs)
                Image(systemName: "chevron.right")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Palette.ink)
            }
            .padding(Space.md)
            .sticker(Palette.saffronSoft)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 4))
        .padding(.horizontal, Space.md)
        .padding(.top, Space.xl)
        .accessibilityIdentifier("kitchen.staples")
    }

    private var emptyKitchen: some View {
        EmptyState(title: "Inventārs ir tukšs!", systemImage: "refrigerator",
                   message: "Pievieno, kas ir mājās — idejas būs no tā, un trūkstošo liksim pirkumos.",
                   color: Palette.mint) {
            Button {
                router.present(.addFood)
            } label: {
                VButtonLabel(title: "Pievienot produktu", systemImage: "plus")
            }
            .buttonStyle(.vPrimary)
            .accessibilityIdentifier("kitchen.empty.add")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 64)
    }

    @ViewBuilder private var emptyShelf: some View {
        if let shelf = selectedShelf {
            EmptyState(title: emptyShelfTitle(shelf), systemImage: "tray",
                       message: "Te vēl nekā nav. Pievieno produktu, un tas parādīsies šeit.",
                       color: Palette.mintSoft) {
                Button {
                    router.present(.addFood)
                } label: {
                    VButtonLabel(title: "Pievienot produktu", systemImage: "plus")
                }
                .buttonStyle(.vSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 48)
        }
    }

    // MARK: Data

    private func items(in shelf: StorageLocation) -> [InventoryItem] {
        model.kitchenItems
            .filter { $0.location == shelf }
            .sorted { a, b in
                let ra = FreshnessCalc.rank(a.status)
                let rb = FreshnessCalc.rank(b.status)
                if ra != rb { return ra < rb }
                return a.name.localizedCompare(b.name) == .orderedAscending
            }
    }

    /// "Saldētava ir tukša" (feminine) / "Ledusskapis ir tukšs".
    private func emptyShelfTitle(_ shelf: StorageLocation) -> String {
        shelf == .freezer ? "\(shelf.title) ir tukša" : "\(shelf.title) ir tukšs"
    }

    private var selectedShelf: StorageLocation? {
        switch filter {
        case .all: return nil
        case .shelf(let s): return s
        }
    }

    /// Running slot index where each shelf starts.
    private func shelfStarts(_ shelves: [StorageLocation]) -> [Int] {
        var starts: [Int] = []
        var n = 0
        for shelf in shelves {
            starts.append(n)
            n += items(in: shelf).count
        }
        return starts
    }

    /// At most 2 wiggles on screen (A-10). With the "Izglāb!" card showing, its first two items
    /// wiggle and the slots stay still; otherwise the first two expiring slots wiggle.
    private func wigglingSlotIDs(_ shelves: [StorageLocation]) -> [String] {
        if filter == .all && !model.expiringSoon.isEmpty { return [] }
        return Array(shelves.flatMap { items(in: $0) }.filter { $0.status.needsAttention }.prefix(2).map(\.id))
    }

    private var visibleShelves: [StorageLocation] {
        switch filter {
        case .all: return StorageLocation.shelves.filter { !items(in: $0).isEmpty }
        case .shelf(let s): return items(in: s).isEmpty ? [] : [s]
        }
    }

    private var staplesSummary: String {
        let names = model.staples.map(\.name)
        if names.isEmpty { return "Pievieno sāli, piparus, eļļu…" }
        let head = names.prefix(5).joined(separator: ", ")
        return names.count > 5 ? head + "…" : head
    }

    private func select(_ f: KitchenFilter) {
        withAnimation(Motion.standard) { filter = f }
    }
}

// MARK: - Pieces

/// Filter chip from v2-07a: selected = ink fill with white text.
private struct KitchenFilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.vSub)
                .monospacedDigit()
                .rollingNumber()
                .lineLimit(1)
                .padding(.horizontal, 16)
                .frame(minHeight: Size.chip)
                .foregroundStyle(isSelected ? Color.white : Palette.ink)
                .background(isSelected ? Palette.ink : Palette.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
                .background(Capsule().fill(Palette.ink).offset(y: isSelected ? 0 : 3))
                .contentShape(Capsule())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 3))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isSelected)
    }
}

/// Inventory slot: CategoryIcon 54 · name · amount, timer tag pinned on top when expiring.
private struct KitchenSlot: View {
    let item: InventoryItem
    /// 0 / 1 for the (max two) slots that wiggle, nil for the rest.
    let wiggleIndex: Int?
    /// Timer tag stamps in only while the slot itself animates in.
    let stampTag: Bool

    var body: some View {
        let status = item.status
        VStack(spacing: 6) {
            CategoryIcon(category: item.category, size: 54)
                .modifier(KitchenDelayedWiggle(index: wiggleIndex ?? 0, isActive: status.needsAttention && wiggleIndex != nil))
            Text(item.name)
                .font(.vBody)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.center)
            Text(item.qtyText ?? " ")
                .font(.vSub)
                .foregroundStyle(Palette.label2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 6)
        .padding(.top, 18)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .top)
        .sticker(Palette.surface, radius: Radius.card)
        .overlay(alignment: .top) {
            if status.needsAttention {
                KitchenTimerTag(freshness: status)
                    .rotationEffect(.degrees(-5))
                    .offset(y: -13)
                    .modifier(KitchenStampIn(delay: 0.25, animate: stampTag))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// "Izglāb {n} produktus!" challenge card (v2-07a).
private struct KitchenRescueCard: View {
    let items: [InventoryItem]
    let onTapItem: (InventoryItem) -> Void
    let onCompose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(spacing: Space.sm) {
                Image(systemName: "timer")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .sticker(Palette.tomato, radius: 18, shadow: 0)
                    .rotationEffect(.degrees(-6))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Izglāb \(items.count) \(Plural.lv(items.count, "produktu", "produktus"))!")
                        .font(.vCardTitle)
                        .rollingNumber()
                    Text("Tiem drīz beigsies termiņš")
                        .font(.vSub)
                        .foregroundStyle(Palette.label2)
                }
            }
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(items.prefix(5).enumerated()), id: \.element.id) { index, item in
                    Button {
                        onTapItem(item)
                    } label: {
                        KitchenRescueItem(item: item, index: index)
                    }
                    .buttonStyle(ChunkyPressStyle(shadow: 3))
                    .frame(maxWidth: .infinity)
                    .popIn(delay: 0.15 + Double(index) * Motion.stagger)
                    .accessibilityIdentifier("kitchen.expiring.\(item.name)")
                }
            }
            Button(action: onCompose) {
                VButtonLabel(title: "Izdomāt vakariņas no tiem", systemImage: "sparkles")
            }
            .buttonStyle(.vSecondary)
            .accessibilityIdentifier("kitchen.useExpiring")
        }
        .padding(Space.md)
        .sticker(Palette.tomatoSoft)
        .padding(.horizontal, Space.md)
    }
}

private struct KitchenRescueItem: View {
    let item: InventoryItem
    let index: Int

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: item.category.symbol)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(item.category.colors.0)
                .frame(width: 52, height: 52)
                .sticker(Palette.surface, radius: 16, shadow: 3)
                // Only the first two wiggle (A-10); their start times differ, so phases are offset.
                .modifier(KitchenDelayedWiggle(index: index, isActive: index < 2))
            Text(KitchenFreshnessText.short(item.status))
                .font(.vCaption)
                .foregroundStyle(item.status.textColor)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.name), \(item.status.label ?? "")")
        .accessibilityAddTraits(.isButton)
    }
}

private struct KitchenLoadingGrid: View {
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 18) {
            ForEach(0..<9, id: \.self) { _ in
                VStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.fill).frame(width: 54, height: 54)
                    RoundedRectangle(cornerRadius: 5).fill(Palette.fillStrong).frame(width: 60, height: 12)
                    RoundedRectangle(cornerRadius: 5).fill(Palette.fill).frame(width: 40, height: 10)
                }
                .frame(maxWidth: .infinity, minHeight: 132)
                .sticker(radius: Radius.card)
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.lg)
        .accessibilityHidden(true)
    }
}

// MARK: - Entrance helpers

private enum KitchenEntranceStyle: Equatable {
    case still
    case rise(Int)
    case pop(delay: Double)
}

/// Entrance decided once, when the view is born, so a lazy slot that is re-created on scroll
/// (or re-rendered after the entrance window closed) never switches modifiers or replays.
private struct KitchenEntrance: ViewModifier {
    @State private var style: KitchenEntranceStyle

    init(_ style: KitchenEntranceStyle) {
        _style = State(initialValue: style)
    }

    @ViewBuilder func body(content: Content) -> some View {
        switch style {
        case .still: content
        case .rise(let index): content.riseIn(index)
        case .pop(let delay): content.popIn(delay: delay)
        }
    }
}

/// Timer tag "stamp": lands from 1.9× with `Motion.pop` (fade only with Reduce Motion).
private struct KitchenStampIn: ViewModifier {
    let delay: Double
    @State private var animate: Bool
    @State private var landed = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    init(delay: Double, animate: Bool) {
        self.delay = delay
        _animate = State(initialValue: animate)
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(landed || !animate || reduce ? 1 : 1.9)
            .opacity(landed || !animate ? 1 : 0)
            .onAppear {
                guard animate, !landed else { return }
                withAnimation(reduce ? Motion.standard : Motion.pop.delay(delay)) { landed = true }
            }
    }
}

/// Sparkle on a freshly added slot (07a): pops in, then fades away.
private struct KitchenSparkle: View {
    @State private var faded = false

    var body: some View {
        Image(systemName: "sparkles")
            .font(.system(size: 22, weight: .black))
            .foregroundStyle(Palette.accent)
            .opacity(faded ? 0 : 1)
            .popIn(delay: 0.4)
            .task {
                try? await Task.sleep(nanoseconds: 1_100_000_000)
                withAnimation(Motion.standard) { faded = true }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
