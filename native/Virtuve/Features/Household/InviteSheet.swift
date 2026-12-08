//  InviteSheet.swift — 10c Uzaicināt (invite code + share link), the "Pievienot bērnu" form
//  (10b child) and 10g "Izveidot mājsaimniecību" (name + Izveidot).

import SwiftUI

// MARK: - 10c Uzaicināt

struct InviteSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRotate = false
    @State private var rotating = false
    @State private var flips = 0

    init() {}

    private var code: String { model.household?.inviteCode ?? "" }
    private var shareURL: URL { URL(string: "virtuve://join/\(code)") ?? URL(string: "virtuve://join")! }
    private var shareText: String {
        "Pievienojies mūsu virtuvei Virtuve lietotnē: \(shareURL.absoluteString) (kods \(code))"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.md) {
                HStack {
                    Spacer()
                    RoundButton(systemImage: "xmark", accessibilityLabel: "Aizvērt") { dismiss() }
                        .accessibilityIdentifier("invite.close")
                }
                Image(systemName: "envelope")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 84, height: 84)
                    .sticker(Palette.grape, radius: 26, shadow: 4)
                    .rotationEffect(.degrees(-6))
                    .popIn()
                    .accessibilityHidden(true)
                Text("Uzaicini komandā!")
                    .font(.vTitle)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .riseIn(1)
                Text("Mājinieks redzēs virtuvi, pirkumus un plānu.")
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
                    .multilineTextAlignment(.center)
                    .riseIn(2)
                codeBoxes
                    .padding(.top, Space.xs)
                Text("Derīgs 7 dienas")
                    .font(.vSub)
                    .foregroundStyle(Palette.label3)
                actions
                    .padding(.top, Space.sm)
                    .riseIn(4)
            }
            .padding(.horizontal, Space.md)
            .padding(.top, Space.md)
            .padding(.bottom, Space.xl)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.bg.ignoresSafeArea())
        .confirmationDialog("Vecais kods vairs nedarbosies.", isPresented: $confirmRotate, titleVisibility: .visible) {
            Button("Izveidot jaunu", role: .destructive) { rotate() }
            Button("Atcelt", role: .cancel) {}
        }
    }

    @ViewBuilder private var codeBoxes: some View {
        if code.isEmpty {
            ProgressView().frame(height: 62)
        } else {
            HStack(spacing: Space.xs) {
                ForEach(Array(Array(code).enumerated()), id: \.offset) { index, letter in
                    InviteLetterBox(letter: String(letter), flips: flips, index: index)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Ielūguma kods: \(code.map { String($0) }.joined(separator: " "))"))
            .accessibilityIdentifier("invite.code")
        }
    }

    private var actions: some View {
        VStack(spacing: Space.md) {
            ShareLink(item: shareURL, subject: Text("Virtuve"), message: Text(shareText)) {
                VButtonLabel(title: "Dalīties ar saiti", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.vColored(Palette.grape))
            .disabled(code.isEmpty)
            .accessibilityIdentifier("invite.share")

            HStack(spacing: Space.sm) {
                Button(action: copy) {
                    VButtonLabel(title: "Kopēt kodu", systemImage: "doc.on.doc")
                }
                .buttonStyle(.vCompact)
                .disabled(code.isEmpty)
                .accessibilityIdentifier("invite.copy")

                if model.isAdmin {
                    Button {
                        Haptics.warning()
                        confirmRotate = true
                    } label: {
                        VButtonLabel(title: "Jauns kods", systemImage: "arrow.clockwise", isLoading: rotating)
                    }
                    .buttonStyle(.vCompact)
                    .disabled(rotating)
                    .accessibilityIdentifier("invite.rotate")
                }
            }
        }
    }

    private func copy() {
        UIPasteboard.general.string = code
        Haptics.light()
        model.toast("Kods nokopēts", systemImage: "doc.on.doc")
    }

    private func rotate() {
        rotating = true
        Task {
            if await model.rotateInvite() != nil {
                flips += 1
                Haptics.success()
            }
            rotating = false
        }
    }
}

/// One letter of the invite code: white sticker box with a grape shadow. Pops in on appear,
/// flips over the X axis when a new code arrives.
private struct InviteLetterBox: View {
    let letter: String
    let flips: Int
    let index: Int

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Text(letter)
            .font(.system(size: 32, weight: .heavy, design: .rounded).monospacedDigit())
            .foregroundStyle(Palette.ink)
            .frame(width: 46, height: 58)
            .background(Palette.surface, in: shape)
            .overlay(shape.strokeBorder(Palette.ink, lineWidth: Size.outline))
            .background(shape.fill(Palette.grape).offset(y: 4))
            .rotation3DEffect(.degrees(Double(flips) * 360), axis: (x: 1, y: 0, z: 0))
            .animation(Motion.deal.delay(Double(index) * 0.05), value: flips)
            .popIn(delay: 0.15 + Double(index) * 0.06)
    }
}

// MARK: - 10b Pievienot bērnu

struct AddChildSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var portion: Portion = .small
    @State private var saving = false

    init() {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.lg) {
                    HStack(spacing: Space.md) {
                        Image(systemName: "figure.child")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 60, height: 60)
                            .sticker(Palette.mint, radius: 18, shadow: 3)
                            .rotationEffect(.degrees(-5))
                            .popIn()
                            .accessibilityHidden(true)
                        Text("Bez konta, pārvaldi tu")
                            .font(.vSub)
                            .foregroundStyle(Palette.label2)
                    }
                    .riseIn(0)
                    StickerField(placeholder: "piem., Līva", text: $name, label: "Vārds", onSubmit: save)
                        .riseIn(1)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("PORCIJA")
                            .font(.vCaption)
                            .foregroundStyle(Palette.label2)
                            .padding(.leading, 4)
                        StickerSegmented(options: Portion.allCases.map { ($0, $0.short) }, selection: $portion)
                            .accessibilityIdentifier("addChild.portion")
                    }
                    .riseIn(2)
                }
                .padding(Space.md)
            }
            .background(Palette.bg.ignoresSafeArea())
            .sheetToolbar("Pievienot bērnu", onCancel: { dismiss() },
                          trailingTitle: "Pievienot", trailingDisabled: name.trimmed.isEmpty,
                          trailingLoading: saving, onTrailing: save)
        }
    }

    private func save() {
        let trimmed = name.trimmed
        guard !trimmed.isEmpty, !saving else { return }
        saving = true
        Task {
            let ok = await model.addChild(name: trimmed, portion: portion)
            saving = false
            if ok {
                Haptics.success()
                model.toast("\(trimmed) ir komandā!")
                dismiss()
            }
        }
    }
}

// MARK: - 10g Izveidot mājsaimniecību

struct CreateHouseholdSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var saving = false

    init() {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.lg) {
                    Image(systemName: "house")
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 88, height: 88)
                        .sticker(Palette.grape, radius: 28, shadow: 4)
                        .rotationEffect(.degrees(-6))
                        .popIn()
                        .accessibilityHidden(true)
                    VStack(spacing: Space.xs) {
                        Text("Izveido savu virtuvi")
                            .font(.vTitle)
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        Text("Mājsaimniecība apvieno virtuvi, pirkumus un plānu visiem mājiniekiem.")
                            .font(.vSub)
                            .foregroundStyle(Palette.label2)
                            .multilineTextAlignment(.center)
                    }
                    .riseIn(1)
                    StickerField(placeholder: "piem., Bērziņu ģimene", text: $name, label: "Nosaukums", onSubmit: create)
                        .riseIn(2)
                }
                .padding(Space.md)
            }
            .background(Palette.bg.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                BottomActionBar {
                    Button(action: create) {
                        VButtonLabel(title: "Izveidot", systemImage: "plus", isLoading: saving)
                    }
                    .buttonStyle(.vPrimary)
                    .disabled(name.trimmed.isEmpty || saving)
                    .accessibilityIdentifier("createHousehold.create")
                }
            }
            .sheetToolbar("Jauna mājsaimniecība", onCancel: { dismiss() })
        }
    }

    private func create() {
        let trimmed = name.trimmed
        guard !trimmed.isEmpty, !saving else { return }
        saving = true
        Task {
            do {
                try await model.createHousehold(name: trimmed)
                Haptics.success()
                saving = false
                dismiss()
            } catch {
                saving = false
                model.failToast { create() }
            }
        }
    }
}
