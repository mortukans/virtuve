//  JoinHouseholdSheet.swift — 00e "Pievienoties".
//  Six code boxes driven by one hidden TextField (caps, no autocorrect, ASCII keyboard,
//  max 6; paste / long-press "Ielīmēt" fills all). Opened from 00a (local sheet inside the
//  onboarding cover), from 10g, or via `virtuve://join/<CODE>` (prefilled). Success dismisses.

import SwiftUI
import UIKit

struct JoinHouseholdSheet: View {
    let code: String?

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var entry = ""
    @State private var isJoining = false
    @State private var isInvalid = false
    @State private var shakeCount = 0
    @State private var didPrefill = false
    @State private var myName = ""
    @State private var asksName = false
    @FocusState private var focused: Bool

    static let length = 6

    /// The profile still has no real name (nil / "Es").
    private var profileNameMissing: Bool {
        let n = model.profile?.displayName?.trimmed ?? ""
        return n.isEmpty || n == "Es"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    icon
                    Text("Ievadi ielūguma kodu")
                        .font(.vTitle)
                        .multilineTextAlignment(.center)
                        .padding(.top, Space.xl)
                        .accessibilityAddTraits(.isHeader)
                        .riseIn(1)
                    Text("Kodu redz mājinieks sadaļā Mēs.")
                        .font(.vSub)
                        .foregroundStyle(Palette.label2)
                        .multilineTextAlignment(.center)
                        .padding(.top, Space.xs)
                        .riseIn(2)
                    codeRow
                        .padding(.top, Space.xl)
                    footnote
                        .padding(.top, Space.md)
                        .riseIn(3)
                    if asksName {
                        // Without it the new member shows up as "Es" for everyone else.
                        StickerField(placeholder: "Tavs vārds", text: $myName, label: "Kā tevi sauc?")
                            .padding(.top, Space.xl)
                            .accessibilityIdentifier("join.myName")
                            .riseIn(4)
                    }
                }
                .padding(.horizontal, Space.lg)
                .padding(.top, Space.xl)
                .padding(.bottom, Space.xl)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Palette.bg.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                BottomActionBar {
                    Button(action: join) {
                        VButtonLabel(title: "Pievienoties", isLoading: isJoining)
                    }
                    .buttonStyle(.vPrimary)
                    .disabled(entry.count < Self.length)
                    .allowsHitTesting(!isJoining)
                    .accessibilityIdentifier("join.submit")
                }
            }
            .sheetToolbar("Pievienoties", onCancel: { dismiss() })
        }
        .onAppear(perform: prefill)
        .task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if !isJoining { focused = true }
        }
    }

    // MARK: header

    private var icon: some View {
        Image(systemName: "house")
            .font(.system(size: 32, weight: .bold))
            .foregroundStyle(Palette.ink)
            .frame(width: 76, height: 76)
            .sticker(Palette.sky, radius: 24, shadow: 4)
            .rotationEffect(.degrees(-6))
            .popIn(delay: 0.05)
            .accessibilityHidden(true)
    }

    // MARK: code boxes

    private var codeRow: some View {
        ZStack {
            // The one real input. Kept 1 pt and colourless so the boxes are what you see;
            // focus comes from tapping the boxes.
            TextField("", text: $entry)
                .focused($focused)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .submitLabel(.join)
                .onSubmit(join)
                .foregroundStyle(.clear)
                .tint(.clear)
                .frame(width: 1, height: 1)
                .accessibilityIdentifier("join.code")

            boxes
        }
        .shake(shakeCount)
        .onChange(of: entry) { old, new in
            let clean = Self.sanitize(new)
            if clean != new { entry = clean; return }
            if isInvalid && old != new { withAnimation(Motion.standard) { isInvalid = false } }
        }
    }

    private var boxes: some View {
        HStack(spacing: 9) {
            ForEach(0..<Self.length, id: \.self) { i in
                JoinCodeBox(character: character(at: i),
                            isActive: focused && i == entry.count,
                            isError: isInvalid)
                    .popIn(delay: 0.12 + Double(i) * 0.05)
            }
        }
        .animation(Motion.pop, value: entry)
        .animation(Motion.standard, value: focused)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .contextMenu {
            Button {
                if let pasted = UIPasteboard.general.string { entry = Self.sanitize(pasted) }
                focused = true
            } label: {
                Label("Ielīmēt", systemImage: "doc.on.clipboard")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Ielūguma kods"))
        .accessibilityValue(Text(entry.isEmpty ? "tukšs" : entry.map { String($0) }.joined(separator: " ")))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(Text("Pieskaries, lai ievadītu kodu"))
        .accessibilityIdentifier("join.boxes")
    }

    private var footnote: some View {
        Text(verbatim: isInvalid ? "Nederīgs ielūguma kods." : "6 burti un cipari")
            .font(isInvalid ? .vSub : .vCaption)
            .foregroundStyle(isInvalid ? Palette.dangerText : Palette.label2)
            .multilineTextAlignment(.center)
            .animation(Motion.standard, value: isInvalid)
            .accessibilityIdentifier("join.hint")
    }

    private func character(at i: Int) -> String? {
        guard i < entry.count else { return nil }
        let idx = entry.index(entry.startIndex, offsetBy: i)
        return String(entry[idx])
    }

    // MARK: actions

    private func prefill() {
        guard !didPrefill else { return }
        didPrefill = true
        if let code { entry = Self.sanitize(code) }
        // Decided once, so the field doesn't vanish mid-typing when the profile reloads.
        asksName = profileNameMissing
    }

    private func join() {
        guard entry.count == Self.length, !isJoining else { return }
        isJoining = true
        isInvalid = false
        let value = entry
        let name = String(myName.trimmed.prefix(40))
        Task {
            do {
                try await model.joinHousehold(code: value, myName: asksName && !name.isEmpty ? name : nil)
                Haptics.success()
                isJoining = false
                focused = false
                dismiss()
            } catch {
                isJoining = false
                if Self.isConnectivity(error) {
                    model.failToast("Ups! Nav savienojuma. Pamēģini vēlreiz.")
                    return
                }
                // Only the server's "no such code" makes the code wrong.
                guard let e = error as? BackendError, ["code_invalid", "invite_invalid"].contains(e.code) else {
                    model.failToast()
                    return
                }
                Haptics.error()
                withAnimation(Motion.standard) { isInvalid = true }
                withAnimation(.linear(duration: 0.45)) { shakeCount += 1 }
            }
        }
    }

    /// Uppercase ASCII letters/digits, max 6. A pasted invite link keeps only what follows "join/".
    static func sanitize(_ raw: String) -> String {
        var source = raw
        if let r = source.range(of: "join/", options: [.caseInsensitive, .backwards]) {
            source = String(source[r.upperBound...])
        }
        let allowed = source.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return String(allowed.prefix(length))
    }

    private static func isConnectivity(_ error: Error) -> Bool {
        if let e = error as? BackendError, e == .offline { return true }
        return error is URLError
    }
}

// MARK: - One code box

private struct JoinCodeBox: View {
    let character: String?
    let isActive: Bool
    let isError: Bool

    private var filled: Bool { character != nil }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 12, style: .continuous) }

    var body: some View {
        ZStack {
            if let character {
                Text(character)
                    .font(.vTitle)
                    .foregroundStyle(Palette.ink)
                    .id(character)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
        .frame(width: 46, height: 56)
        .background(boxFill, in: shape)
        .overlay(shape.strokeBorder(Palette.ink, lineWidth: Size.outline))
        .background(shape.fill(Palette.ink).offset(y: filled ? 4 : 0))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Palette.accent, lineWidth: 3)
                .padding(-4)
                .opacity(isActive ? 1 : 0)
        )
        .scaleEffect(filled ? 1 : 0.97)
    }

    private var boxFill: Color {
        if isError && filled { return Palette.tomatoSoft }
        return filled ? Palette.surface : Palette.fill
    }
}
