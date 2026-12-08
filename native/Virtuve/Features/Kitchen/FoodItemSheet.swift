//  FoodItemSheet.swift — 07d Produkts (sheet, .medium → .large). Mockup v2-07d-Produkts,
//  spec specs/07-Virtuve.md §07d. Big chunky actions: Izmantot šovakar! · Viss apēsts ·
//  Daļa palika (amount prompt) · Labot (KitchenFoodForm, pushed inside the sheet) · Dzēst.

import SwiftUI

struct FoodItemSheet: View {
    let itemID: String

    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var editing = false
    @State private var editDraft = KitchenFoodDraft()
    @State private var saving = false
    @State private var askPart = false
    @State private var partText = ""
    @State private var confirmDelete = false

    init(itemID: String) {
        self.itemID = itemID
    }

    private var item: InventoryItem? { model.inventory.first { $0.id == itemID } }

    var body: some View {
        NavigationStack {
            Group {
                if let item {
                    detail(item)
                } else if model.loadState == .loaded {
                    missing
                } else {
                    ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle(item?.name ?? "Produkts")
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $editing) { editView }
            .withRoutes()
        }
    }

    // MARK: Detail

    private func detail(_ item: InventoryItem) -> some View {
        ScrollView {
            VStack(spacing: Space.sm) {
                headerIcon(item)
                Text(item.name)
                    .font(.vTitle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .riseIn(1)
                    .accessibilityAddTraits(.isHeader)
                metaRow(item)
                    .riseIn(2)
                actions(item)
                    .riseIn(3)
            }
            .padding(.horizontal, Space.md)
            .padding(.top, Space.lg)
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .overlay(alignment: .topTrailing) {
            RoundButton(systemImage: "xmark", accessibilityLabel: "Aizvērt") { dismiss() }
                .padding(.trailing, Space.md)
                .padding(.top, Space.md)
                .accessibilityIdentifier("food.close")
        }
        .alert("Cik palika?", isPresented: $askPart) {
            TextField("piem., 200 g", text: $partText)
            Button("Saglabāt") {
                let remaining = partText
                Task { @MainActor in await model.usePart(item, remaining: remaining) }
            }
            Button("Atcelt", role: .cancel) {}
        } message: {
            Text("Atstāj tukšu, ja palika mazliet.")
        }
        .confirmationDialog("Dzēst \(item.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Dzēst", role: .destructive) { delete(item) }
            Button("Atcelt", role: .cancel) {}
        }
    }

    private func headerIcon(_ item: InventoryItem) -> some View {
        CategoryIcon(category: item.category, size: 72)
            .background(RoundedRectangle(cornerRadius: 72 * 0.33, style: .continuous).fill(Palette.ink).offset(y: 4))
            .modifier(KitchenDelayedWiggle(index: 0, isActive: item.status.needsAttention))
            .popIn()
    }

    private func metaRow(_ item: InventoryItem) -> some View {
        FlowLayout(spacing: Space.xs) {
            if let qty = item.qtyText, !qty.trimmed.isEmpty {
                Pill(text: qty, fg: Palette.ink, bg: Palette.surface)
            }
            Pill(text: item.location.title, fg: Palette.ink, bg: Palette.skySoft)
            if let iso = item.expiresOn, Day.date(iso) != nil {
                KitchenDaysTag(iso: iso)
            } else {
                FreshnessLabel(freshness: item.status)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("food.meta")
    }

    private func actions(_ item: InventoryItem) -> some View {
        VStack(spacing: Space.sm) {
            Button {
                router.present(.composer(ComposerSeed(focusItemID: item.id, preferExpiring: true)))
            } label: {
                VButtonLabel(title: "Izmantot šovakar!", systemImage: "sparkles")
            }
            .buttonStyle(.vPrimary)
            .accessibilityIdentifier("food.useTonight")

            HStack(spacing: Space.sm) {
                Button {
                    dismiss()
                    Task { @MainActor in await model.useUp(item) }
                } label: {
                    VButtonLabel(title: "Viss apēsts", systemImage: "checkmark")
                }
                .buttonStyle(.vSecondary)
                .accessibilityIdentifier("food.usedAll")

                Button {
                    partText = ""
                    askPart = true
                } label: {
                    VButtonLabel(title: "Daļa palika")
                }
                .buttonStyle(.vSecondary)
                .accessibilityIdentifier("food.usedPart")
            }

            HStack(spacing: Space.sm) {
                Button {
                    editDraft = KitchenFoodDraft(item: item)
                    editing = true
                } label: {
                    VButtonLabel(title: "Labot", systemImage: "pencil")
                }
                .buttonStyle(.vSecondary)
                .accessibilityIdentifier("food.edit")

                Button {
                    Haptics.warning()
                    confirmDelete = true
                } label: {
                    VButtonLabel(title: "Dzēst", systemImage: "trash")
                        .foregroundStyle(Palette.dangerText)
                }
                .buttonStyle(.vSecondary)
                .accessibilityIdentifier("food.delete")
            }
        }
        .padding(.top, Space.xs)
    }

    private var missing: some View {
        EmptyState(title: "Produkts vairs nav virtuvē", systemImage: "questionmark",
                   message: "Iespējams, kāds to jau izlietoja.", color: Palette.mint) {
            Button { dismiss() } label: { VButtonLabel(title: "Aizvērt") }
                .buttonStyle(.vSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Edit (07c form inside the sheet)

    private var editView: some View {
        KitchenFoodForm(draft: $editDraft, pool: KitchenFoodCatalog.pool(model.inventory), autoFocus: false)
            .sheetToolbar("Labot",
                          onCancel: { editing = false },
                          trailingTitle: "Saglabāt",
                          trailingDisabled: !editDraft.isValid,
                          trailingLoading: saving,
                          onTrailing: saveEdit)
            .navigationBarBackButtonHidden(true)
            .toolbar(.visible, for: .navigationBar)
    }

    private func saveEdit() {
        guard editDraft.isValid, !saving else { return }
        let patch = editDraft.asPatch
        saving = true
        Task { @MainActor in
            let ok = await model.updateFood(itemID, patch)
            saving = false
            if ok {
                Haptics.success()
                editing = false
            }
        }
    }

    private func delete(_ item: InventoryItem) {
        dismiss()
        Task { @MainActor in await model.deleteFood(item) }
    }
}
