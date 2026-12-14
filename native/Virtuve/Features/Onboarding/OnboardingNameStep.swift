//  OnboardingNameStep.swift — 00d "Kā sauksim jūsu māju?"
//  House name (prefilled "Mūsu mājas", inline error when empty), "Kā tevi sauc?" (optional,
//  prefilled from the profile / Sign in with Apple full name), optional Sign in with Apple
//  (hidden once linked). "Sākt spēli!" saves my name, creates the household with the draft's
//  priorities + my diet/never prefs. RootView dismisses the cover once it's loaded.

import SwiftUI
import AuthenticationServices
import CryptoKit

struct OnboardingNameStep: View {
    @Environment(AppModel.self) private var model
    @Bindable var draft: OnboardingDraft
    let onBack: () -> Void

    @State private var isCreating = false
    @State private var showFailure = false
    @State private var shakeCount = 0
    @State private var appleNonce: String?
    @State private var appleBusy = false
    @FocusState private var nameFocused: Bool
    @FocusState private var myNameFocused: Bool

    private var nameIsEmpty: Bool { draft.name.trimmed.isEmpty }
    private var appleLinked: Bool { model.session?.isAppleLinked == true }

    var body: some View {
        OnboardingStepScaffold(step: 3, onBack: onBack, onSkip: { create(skipping: true) }) {
            OnboardingTitle(title: "Kā sauksim jūsu māju?",
                            subtitle: "Mājinieki to redzēs, kad pievienosies.",
                            symbol: "house", tint: Palette.accent)
            nameField
                .padding(.top, Space.xl)
                .riseIn(1)
            myNameField
                .padding(.top, Space.lg)
                .riseIn(2)
            if !appleLinked {
                appleSection
                    .padding(.top, Space.xl)
                    .riseIn(3)
            }
        } bottom: {
            Button {
                create(skipping: false)
            } label: {
                VButtonLabel(title: "Sākt spēli!", systemImage: "bolt.fill", isLoading: isCreating)
            }
            .buttonStyle(.vPrimary)
            .allowsHitTesting(!isCreating)
            .accessibilityIdentifier("onboarding.finish")
        }
        .alert("Neizdevās izveidot. Pamēģini vēlreiz.", isPresented: $showFailure) {
            Button("Mēģināt vēlreiz") { create(skipping: true) }
            Button("Atcelt", role: .cancel) {}
        }
        .onAppear { draft.prefillMyName(model.profile?.displayName) }
    }

    // MARK: my name

    /// "Kā tevi sauc?" — the member name others see in votes and on Mēs. Optional.
    private var myNameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("KĀ TEVI SAUC?")
                .font(.vCaption)
                .foregroundStyle(Palette.label2)
                .tracking(0.4)
                .padding(.leading, 4)
                .accessibilityHidden(true)

            TextField("Tavs vārds", text: myNameBinding)
                .font(.vBody)
                .focused($myNameFocused)
                .submitLabel(.done)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .textContentType(.givenName)
                .padding(.horizontal, Space.md)
                .frame(minHeight: Size.field)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                        .strokeBorder(myNameFocused ? Palette.accent : Palette.ink, lineWidth: myNameFocused ? 3 : 2)
                )
                .background(
                    RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                        .fill(Palette.ink).offset(y: 3)
                )
                .accessibilityLabel(Text("Tavs vārds"))
                .accessibilityIdentifier("onboarding.myName")

            Text("Mājinieki to redzēs balsojumos un sadaļā Mēs.")
                .font(.vCaption)
                .foregroundStyle(Palette.label2)
                .padding(.leading, 4)
                .padding(.top, 2)
        }
        .animation(Motion.standard, value: myNameFocused)
    }

    private var myNameBinding: Binding<String> {
        Binding(get: { draft.myName }, set: { draft.myName = String($0.prefix(40)) })
    }

    // MARK: name

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("MĀJAS NOSAUKUMS")
                .font(.vCaption)
                .foregroundStyle(Palette.label2)
                .tracking(0.4)
                .padding(.leading, 4)
                .accessibilityHidden(true)

            TextField(OnboardingDraft.defaultName, text: $draft.name)
                .font(.vBody)
                .focused($nameFocused)
                .submitLabel(.done)
                .textInputAutocapitalization(.sentences)
                .padding(.horizontal, Space.md)
                .frame(minHeight: Size.field)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                        .strokeBorder(fieldStroke, lineWidth: nameFocused || nameIsEmpty ? 3 : 2)
                )
                .background(
                    RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                        .fill(Palette.ink).offset(y: 3)
                )
                .background(
                    RoundedRectangle(cornerRadius: Radius.field + 6, style: .continuous)
                        .fill(Palette.accent.opacity(nameFocused ? 0.35 : 0))
                        .padding(-6)
                )
                .shake(shakeCount)
                .accessibilityLabel(Text("Mājas nosaukums"))
                .accessibilityIdentifier("onboarding.name")

            if nameIsEmpty {
                Text("Lūdzu, ievadi nosaukumu.")
                    .font(.vCaption)
                    .foregroundStyle(Palette.dangerText)
                    .padding(.leading, 4)
                    .padding(.top, 2)
                    .transition(.opacity)
                    .accessibilityIdentifier("onboarding.name.error")
            }
        }
        .animation(Motion.standard, value: nameIsEmpty)
        .animation(Motion.standard, value: nameFocused)
    }

    private var fieldStroke: Color {
        if nameIsEmpty { return Palette.danger }
        return nameFocused ? Palette.accent : Palette.ink
    }

    // MARK: Sign in with Apple (optional)

    private var appleSection: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("KONTS · NAV OBLIGĀTS")
                .font(.vCaption)
                .foregroundStyle(Palette.label2)
                .tracking(0.4)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)

            SignInWithAppleButton(.continue, onRequest: { request in
                configureApple(request)
            }, onCompletion: { result in
                handleApple(result)
            })
            .signInWithAppleButtonStyle(.black)
            .frame(height: Size.button)
            .clipShape(RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: Radius.button, style: .continuous)
                    .fill(Palette.ink).offset(y: 4)
            )
            .overlay {
                if appleBusy {
                    ZStack {
                        RoundedRectangle(cornerRadius: Radius.button, style: .continuous).fill(Palette.ink)
                        ProgressView().tint(.white)
                    }
                }
            }
            .disabled(appleBusy)
            .accessibilityIdentifier("onboarding.apple")

            Text("Konts vajadzīgs, lai sinhronizētu virtuvi starp ierīcēm. Vari pierakstīties arī vēlāk iestatījumos.")
                .font(.vCaption)
                .foregroundStyle(Palette.label2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Space.xxs)
        }
    }

    private func configureApple(_ request: ASAuthorizationAppleIDRequest) {
        let raw = OnboardingNonce.random()
        appleNonce = raw
        request.requestedScopes = [.fullName]
        request.nonce = OnboardingNonce.sha256(raw)
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                model.failToast("Neizdevās pierakstīties.")
                return
            }
            let rawNonce = appleNonce
            // Apple shares the name only on the very first authorisation — catch it now.
            if let given = credential.fullName?.givenName?.trimmed, !given.isEmpty, draft.myName.trimmed.isEmpty {
                draft.myName = String(given.prefix(40))
            }
            appleBusy = true
            Task {
                // Supabase gets the RAW nonce; Apple got its SHA-256.
                let ok = await model.signInWithApple(idToken: idToken, nonce: rawNonce)
                appleBusy = false
                if ok {
                    // A returning Apple account may already carry a name.
                    if draft.myName.trimmed.isEmpty, let n = model.profile?.displayName?.trimmed, !n.isEmpty, n != "Es" {
                        draft.myName = n
                    }
                    Haptics.success()
                    model.toast("Pierakstījies ar Apple", systemImage: "applelogo")
                }
            }
        case .failure(let error):
            if let authError = error as? ASAuthorizationError, authError.code == .canceled { return }
            model.failToast("Neizdevās pierakstīties.")
        }
    }

    // MARK: create

    private func create(skipping: Bool) {
        guard !isCreating else { return }
        var name = draft.name.trimmed
        if name.isEmpty {
            if skipping {
                name = OnboardingDraft.defaultName
            } else {
                Haptics.error()
                withAnimation(.linear(duration: 0.45)) { shakeCount += 1 }
                nameFocused = true
                return
            }
        }
        nameFocused = false
        myNameFocused = false
        isCreating = true
        let settings = draft.makeSettings()
        let prefs = draft.makePrefs()
        let myName = draft.myName.trimmed
        // Šovakar picks this up on its first load and throws confetti.
        UserDefaults.standard.set(true, forKey: OnboardingDraft.celebrateKey)
        Task {
            do {
                try await model.createHousehold(name: name, settings: settings, myPrefs: prefs,
                                                myName: myName.isEmpty ? nil : myName)
                // No `.success` here: Šovakar plays it together with the confetti on its first
                // load (S-00d-1, `celebrateKey`), so onboarding done is one haptic, not two (H-06).
                // The cover stays up until the household is loaded (AppModel.finishingOnboarding);
                // RootView dismisses it once `needsOnboarding` flips. Just in case it didn't:
                if model.needsOnboarding { isCreating = false }
            } catch {
                UserDefaults.standard.removeObject(forKey: OnboardingDraft.celebrateKey)
                isCreating = false
                showFailure = true
            }
        }
    }
}

// MARK: - Nonce for Sign in with Apple

enum OnboardingNonce {
    private static let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._")

    /// Random URL-safe string (SystemRandomNumberGenerator is cryptographically secure on Apple platforms).
    static func random(length: Int = 32) -> String {
        var generator = SystemRandomNumberGenerator()
        var out = ""
        out.reserveCapacity(length)
        for _ in 0..<length {
            let index = Int.random(in: 0..<charset.count, using: &generator)
            out.append(charset[index])
        }
        return out
    }

    /// Lowercase hex SHA-256 — what Apple expects in `request.nonce`.
    static func sha256(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
