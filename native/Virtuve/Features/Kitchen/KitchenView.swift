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
                main
            }
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .refreshable { await model.refreshAll() }
        .animation(Motion.standard, value: filter)
        .animation(Motion.standard, value: model.kitchenItems.map(\.id))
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
                .riseIn(1)
                .padding(.top, Space.xs)
        }
        let shelves = visibleShelves
        if shelves.isEmpty {
            emptyShelf
        } else {
            ForEach(shelves) { shelf in
                shelfSection(shelf)
            }
        }
        if filter == .all {
            staplesRow
        }
    }

    private func shelfSection(_ shelf: StorageLocation) -> some View {
        let list = items(in: shelf)
        return VStack(alignment: .leading, spacing: Space.sm) {
            Text(shelf.title)
                .font(.vSection)
                .padding(.horizontal, Space.lg)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3), spacing: 24) {
                ForEach(Array(list.enumerated()), id: \.element.id) { index, item in
                    slot(item, index: index)
                }
            }
            .padding(.horizontal, Space.md)
            .padding(.top, 12)
        }
        .padding(.top, Space.xl)
    }

    private func slot(_ item: InventoryItem, index: Int) -> some View {
        Button {
            router.present(.foodItem(id: item.id))
        } label: {
            KitchenSlot(item: item, index: index)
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
        .transition(.scale(scale: 0.3).combined(with: .opacity))
        .riseIn(index < 9 ? index + 4 : 0)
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
    let index: Int

    var body: some View {
        let status = item.status
        VStack(spacing: 6) {
            CategoryIcon(category: item.category, size: 54)
                .modifier(KitchenDelayedWiggle(index: index, isActive: status.needsAttention))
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
                    .popIn(delay: 0.25)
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
                .modifier(KitchenDelayedWiggle(index: index + 2))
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
