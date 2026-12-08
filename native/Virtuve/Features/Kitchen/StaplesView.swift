//  StaplesView.swift — 07e Vienmēr mājās (pushed from Virtuve). Mockup v2-07e-Vienmer-majas,
//  spec specs/07-Virtuve.md §07e. Add field + wrapping TagChips; every change auto-saves via
//  `model.setStaples(names)`; removal shows a toast with undo. No Save/Cancel buttons.

import SwiftUI

struct StaplesView: View {
    @Environment(AppModel.self) private var model

    @State private var names: [String] = []
    @State private var newName = ""
    @FocusState private var fieldFocused: Bool

    init() {}

    var body: some View {
        Group {
            if model.household == nil {
                NoHouseholdView(color: Palette.mint)
            } else {
                content
            }
        }
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle("Vienmēr mājās")
        .navigationBarTitleDisplayMode(.inline)
        .virtuveNavBar()
        .onAppear { sync() }
        .onChange(of: model.staples.map(\.name)) { _, _ in sync() }
    }

    private var content: some View {
        ScrollView {
            VStack(spacing: Space.lg) {
                Image(systemName: "house")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 84, height: 84)
                    .sticker(Palette.accent, radius: 26, shadow: 4)
                    .rotationEffect(.degrees(-6))
                    .popIn()
                    .padding(.top, Space.sm)
                    .accessibilityHidden(true)
                Text("Šie produkti gandrīz vienmēr ir mājās. Idejās tos uzskatām par esošiem.")
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Space.md)
                    .riseIn(1)
                addRow
                    .riseIn(2)
                tags
                    .riseIn(3)
            }
            .padding(.horizontal, Space.md)
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private var addRow: some View {
        HStack(spacing: Space.sm) {
            TextField("piem., sojas mērce", text: $newName)
                .font(.vBody)
                .focused($fieldFocused)
                .submitLabel(.done)
                .onSubmit { add() }
                .padding(.horizontal, 16)
                .frame(minHeight: Size.field)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                    .strokeBorder(fieldFocused ? Palette.accent : Palette.ink, lineWidth: fieldFocused ? 3 : Size.outline))
                .background(RoundedRectangle(cornerRadius: Radius.field, style: .continuous).fill(Palette.ink).offset(y: 4))
                .accessibilityLabel("Pievienot, piem., sojas mērce")
                .accessibilityIdentifier("staples.field")
            RoundButton(systemImage: "plus", accessibilityLabel: "Pievienot", fill: Palette.accent, size: 54) {
                add()
            }
            .disabled(newName.trimmed.isEmpty)
            .opacity(newName.trimmed.isEmpty ? 0.5 : 1)
            .accessibilityIdentifier("staples.add")
        }
    }

    @ViewBuilder private var tags: some View {
        if names.isEmpty {
            Text("Vēl nav neviena produkta. Pievieno, piem., sāli vai eļļu.")
                .font(.vSub)
                .foregroundStyle(Palette.label3)
                .multilineTextAlignment(.center)
                .padding(.top, Space.sm)
        } else {
            FlowLayout(spacing: 10) {
                ForEach(names, id: \.self) { name in
                    TagChip(title: name, tint: tint(for: name)) { remove(name) }
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                        .accessibilityIdentifier("staples.tag.\(name)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(Motion.pop, value: names)
        }
    }

    // MARK: Logic

    private func sync() {
        names = model.staples.map(\.name)
    }

    private func tint(for name: String) -> Color? {
        switch ShoppingParse.category(for: name) {
        case .other, .condiments: return nil
        case let c: return c.colors.1
        }
    }

    private func add() {
        let name = newName.trimmed.capitalizedFirst
        guard !name.isEmpty else { return }
        newName = ""
        guard !names.contains(where: { $0.folded == name.folded }) else {
            Haptics.error()
            return
        }
        Haptics.selection()
        withAnimation(Motion.pop) { names.append(name) }
        let all = names
        Task { @MainActor in await model.setStaples(all) }
    }

    private func remove(_ name: String) {
        withAnimation(Motion.pop) { names.removeAll { $0 == name } }
        let all = names
        let m = model
        m.toast("\(name) noņemts", undo: {
            var current = m.staples.map(\.name)
            if !current.contains(where: { $0.folded == name.folded }) { current.append(name) }
            Task { @MainActor in await m.setStaples(current) }
        })
        Task { @MainActor in await m.setStaples(all) }
    }
}
