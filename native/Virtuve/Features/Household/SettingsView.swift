//  SettingsView.swift — 10e Iestatījumi (profile, account, household settings, sign-out /
//  leave / delete), 10f Svarīgākais (3-column tile grid, up to 3), Cik patīk gatavot (single
//  choice) and Virtuves aprīkojums (multi-select). Everything auto-saves through
//  `model.updateHousehold(...)`; only admins can change household settings.

import SwiftUI
import AuthenticationServices
import CryptoKit

// MARK: - 10e Iestatījumi

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var confirmSignOut = false
    @State private var confirmLeave = false
    @State private var confirmDelete = false
    @State private var nonce: String?
    @State private var showBudget = false
    @State private var budgetText = ""

    init() {}

    private var settings: HouseholdSettings { model.household?.settings ?? HouseholdSettings() }
    private var canEdit: Bool { model.isAdmin }
    private var displayName: String {
        if let p = model.profile?.displayName, !p.trimmed.isEmpty { return p }
        return model.me?.displayName ?? ""
    }
    /// The server's placeholder member name when nobody told us theirs.
    private var hasRealName: Bool { !displayName.trimmed.isEmpty && displayName.trimmed != "Es" }
    /// Only a linked (Apple) account can be signed back into. For an anonymous user "Iziet"
    /// would orphan the household for good, so the row is hidden until an account is linked.
    private var canSignOut: Bool { model.session?.isAppleLinked == true }
    private var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 10c–e: groups rise in. Safe since the kit caps the fade-in delay at 0.08 s, so
                // the page is never a blank cream screen during the push (QA #12/#26).
                SettingsSectionTitle(text: "Profils")
                    .riseIn(0)
                profileGroup
                    .riseIn(1)
                if model.session?.isAppleLinked != true {
                    SettingsFooter(text: "Konts vajadzīgs, lai sinhronizētu virtuvi starp ierīcēm.")
                        .riseIn(2)
                }
                if model.household != nil {
                    SettingsSectionTitle(text: "Mūsu māja")
                        .riseIn(2)
                    householdGroup
                        .riseIn(3)
                    SettingsFooter(text: canEdit
                                   ? "Šie iestatījumi ietekmē visas AI idejas un nedēļas plānu."
                                   : "Mainīt var administrators.")
                        .riseIn(4)
                } else if model.isLoadingHousehold {
                    SettingsSectionTitle(text: "Mūsu māja")
                        .riseIn(2)
                    SkeletonRows(count: 5, rowHeight: Size.rowMin, showsAvatar: true)
                        .padding(.horizontal, Space.md)
                }
                accountGroup
                    .padding(.top, Space.lg)
                    .riseIn(5)
                Text("Virtuve \(version)")
                    .font(.vCaption)
                    .foregroundStyle(Palette.label3)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Space.lg)
                    .riseIn(6)
            }
            .padding(.bottom, Space.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle("Iestatījumi")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .virtuveNavBar()
        .alert("Nedēļas budžets", isPresented: $showBudget) {
            TextField("€", text: $budgetText)
                .keyboardType(.numberPad)
            Button("Saglabāt") { applyBudget() }
            Button("Atcelt", role: .cancel) {}
        } message: {
            Text("Cik eiro nedēļā tērējat pārtikai?")
        }
    }

    // MARK: profile

    private var profileGroup: some View {
        StickerGroup {
            SettingsInlineEditRow(systemImage: "person.2", tint: Palette.grapeSoft, title: "Vārds",
                                  value: displayName, editable: true, identifier: "settings.name") { newName in
                Task { await model.setDisplayName(newName) }
            }
            DashedDivider()
            accountRow
        }
    }

    @ViewBuilder private var accountRow: some View {
        if model.session?.isAppleLinked == true {
            StickerRow(systemImage: "checkmark", tint: Palette.mintSoft, title: "Konts", value: "✓ Apple", chevron: false)
                .accessibilityIdentifier("settings.account")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                StickerRow(systemImage: "person.crop.circle", tint: Palette.skySoft, title: "Konts", value: "Nav piesaistīts", chevron: false)
                SignInWithAppleButton(.continue, onRequest: configureAppleRequest, onCompletion: completeAppleSignIn)
                    .signInWithAppleButtonStyle(.black)
                    .frame(height: 50)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.compactButton, style: .continuous))
                    .padding(.horizontal, Space.md)
                    .padding(.bottom, Space.md)
                    .accessibilityIdentifier("settings.apple")
            }
        }
    }

    // MARK: household

    private var householdGroup: some View {
        StickerGroup {
            SettingsInlineEditRow(systemImage: "house", tint: Palette.saffronSoft, title: "Nosaukums",
                                  value: model.household?.name ?? "", editable: canEdit,
                                  identifier: "settings.householdName") { newName in
                Task { await model.updateHousehold(name: newName) }
            }
            DashedDivider()
            linkRow(.settingsPriorities, systemImage: "star.fill", tint: Palette.lemonSoft,
                    title: "Svarīgākais", value: prioritiesValue, id: "settings.priorities")
            DashedDivider()
            linkRow(.settingsCookingLove, systemImage: "flame", tint: Palette.tomatoSoft,
                    title: "Cik patīk gatavot", value: SettingsCopy.cookingShort(settings.cookingLove), id: "settings.cookingLove")
            DashedDivider()
            linkRow(.settingsEquipment, systemImage: "cube", tint: Palette.skySoft,
                    title: "Virtuves aprīkojums", value: "\(settings.equipment.count)", id: "settings.equipment")
            DashedDivider()
            budgetRow
        }
    }

    private var prioritiesValue: String {
        let n = settings.selectedPriorities.count
        return n == 0 ? "Nav izvēlēts" : "\(n) \(Plural.lv(n, "izvēlēts", "izvēlēti"))"
    }

    @ViewBuilder
    private func linkRow(_ route: Route, systemImage: String, tint: Color, title: String, value: String, id: String) -> some View {
        if canEdit {
            NavigationLink(value: route) {
                StickerRow(systemImage: systemImage, tint: tint, title: title, value: value)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(id)
        } else {
            StickerRow(systemImage: systemImage, tint: tint, title: title, value: value, chevron: false)
                .accessibilityIdentifier(id)
        }
    }

    private var budgetRow: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "eurosign")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(width: 36, height: 36)
                .sticker(Palette.mintSoft, radius: 11, shadow: 0)
            Text("Nedēļas budžets").font(.vBody)
            Spacer(minLength: 4)
            if let budget = settings.weeklyBudget {
                Button {
                    budgetText = String(Int(budget))
                    showBudget = true
                } label: {
                    Text(verbatim: "€\(Int(budget))")
                        .underline(canEdit)
                        .font(.vSub)
                        .foregroundStyle(Palette.label2)
                }
                .buttonStyle(.plain)
                .disabled(!canEdit)
                .accessibilityLabel(Text("Budžets \(Int(budget)) eiro"))
                .accessibilityIdentifier("settings.budgetAmount")
            }
            Toggle("Nedēļas budžets", isOn: budgetEnabled)
                .labelsHidden()
                .tint(Palette.mint)
                .disabled(!canEdit)
                .accessibilityIdentifier("settings.budget")
        }
        .padding(.horizontal, Space.md)
        .frame(minHeight: Size.rowMin)
    }

    private var budgetEnabled: Binding<Bool> {
        Binding(
            get: { settings.weeklyBudget != nil },
            set: { on in
                var updated = settings
                updated.weeklyBudget = on ? (updated.weeklyBudget ?? 100) : nil
                Haptics.selection()
                Task { await model.updateHousehold(settings: updated) }
                if on {
                    budgetText = String(Int(updated.weeklyBudget ?? 100))
                    showBudget = true
                }
            }
        )
    }

    private func applyBudget() {
        let digits = budgetText.filter { $0.isNumber }
        guard let value = Double(digits), value > 0 else { return }
        var updated = settings
        updated.weeklyBudget = value
        Task { await model.updateHousehold(settings: updated) }
    }

    // MARK: account actions

    private var accountGroup: some View {
        StickerGroup {
            if canSignOut {
                signOutRow
                DashedDivider()
            }
            if model.household != nil {
                leaveRow
                DashedDivider()
            }
            deleteRow
        }
    }

    private var signOutRow: some View {
        Button {
            Haptics.warning()
            confirmSignOut = true
        } label: {
            StickerRow(systemImage: "rectangle.portrait.and.arrow.right", tint: Palette.fill, title: "Iziet no konta")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.signOut")
        .confirmationDialog("Iziet no konta?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Iziet", role: .destructive) {
                Task {
                    await model.signOut()
                    router.popToRoot(.household)
                }
            }
            Button("Atcelt", role: .cancel) {}
        } message: {
            Text("Šajā ierīcē virtuve, pirkumi un plāns pazudīs, līdz atkal pierakstīsies ar Apple.")
        }
    }

    private var leaveRow: some View {
        Button {
            Haptics.warning()
            confirmLeave = true
        } label: {
            StickerRow(systemImage: "rectangle.portrait.and.arrow.right", tint: Palette.tomatoSoft,
                       title: "Pamest mājsaimniecību", chevron: false, titleColor: Palette.dangerText)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.leave")
        .confirmationDialog("Pamest \(model.household?.name ?? "mājsaimniecību")?", isPresented: $confirmLeave,
                            titleVisibility: .visible) {
            Button("Pamest", role: .destructive) {
                Task {
                    if await model.leaveHousehold() { router.popToRoot(.household) }
                }
            }
            Button("Atcelt", role: .cancel) {}
        } message: {
            Text("Tu vairs neredzēsi kopīgo virtuvi un sarakstu.")
        }
    }

    private var deleteRow: some View {
        Button {
            Haptics.warning()
            confirmDelete = true
        } label: {
            StickerRow(systemImage: "trash", tint: Palette.tomatoSoft, title: "Dzēst kontu un datus",
                       chevron: false, titleColor: Palette.dangerText)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.delete")
        .confirmationDialog("Dzēst kontu un visus datus?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Jā, dzēst visu", role: .destructive) {
                Task {
                    if await model.deleteAccount() { router.popToRoot(.household) }
                }
            }
            Button("Atcelt", role: .cancel) {}
        } message: {
            Text("Visi tavi dati tiks neatgriezeniski dzēsti. Šo nevar atsaukt.")
        }
    }

    // MARK: Sign in with Apple

    private func configureAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        let raw = SettingsNonce.random()
        nonce = raw
        request.requestedScopes = [.fullName, .email]
        request.nonce = SettingsNonce.sha256(raw)
    }

    private func completeAppleSignIn(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let token = String(data: tokenData, encoding: .utf8) else {
                model.failToast("Neizdevās pierakstīties.")
                return
            }
            let givenName = credential.fullName?.givenName
            let rawNonce = nonce
            Task {
                let ok = await model.signInWithApple(idToken: token, nonce: rawNonce)
                guard ok else { return }
                // Apple shares the name only on the first sign-in; use it over the "Es" placeholder.
                if let givenName, !givenName.trimmed.isEmpty, !hasRealName {
                    await model.setDisplayName(givenName)
                }
                Haptics.success()
                model.toast("Konts piesaistīts")
            }
        case .failure(let error):
            if let authError = error as? ASAuthorizationError, authError.code == .canceled { return }
            model.failToast("Neizdevās pierakstīties.")
        }
    }
}

// MARK: - 10f Svarīgākais

struct PrioritiesView: View {
    @Environment(AppModel.self) private var model
    @State private var selected: [PriorityKey] = []
    @State private var loadedFor: String?
    @State private var shakes: [PriorityKey: Int] = [:]

    init() {}

    private var canEdit: Bool { model.isAdmin }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: Space.sm), count: 3)

    var body: some View {
        ScrollView {
            VStack(spacing: Space.lg) {
                Text("Izvēlies līdz 3. Lai izvēlētos citu, vispirms noņem kādu.")
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Space.lg)
                    .riseIn(0)
                LazyVGrid(columns: columns, spacing: Space.md) {
                    ForEach(Array(PriorityKey.allCases.enumerated()), id: \.element) { index, key in
                        tile(key).riseIn(index + 1)
                    }
                }
                .padding(.horizontal, Space.md)
                counter
                    .riseIn(PriorityKey.allCases.count + 1)
                if !canEdit {
                    Text("Mainīt var administrators.")
                        .font(.vSub)
                        .foregroundStyle(Palette.label2)
                }
            }
            .padding(.top, Space.sm)
            .padding(.bottom, Space.xxl)
        }
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle("Svarīgākais")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .virtuveNavBar()
        .onAppear { sync() }
        .onChange(of: model.householdID) { _, _ in sync() }
    }

    private func tile(_ key: PriorityKey) -> some View {
        let on = selected.contains(key)
        return Button { toggle(key) } label: {
            VStack(spacing: Space.xs) {
                Image(systemName: key.symbol)
                    .font(.system(size: 19, weight: .bold))
                    .frame(width: 46, height: 46)
                    .background(Palette.surface, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
                Text(key.title)
                    .font(.vSub)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 6)
            .padding(.vertical, Space.md)
            .frame(maxWidth: .infinity, minHeight: 124)
            .sticker(on ? PrioritiesStyle.color(key) : Palette.surface, radius: Radius.card)
            .overlay(alignment: .topTrailing) {
                if on {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .black))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Palette.ink, in: Circle())
                        .offset(x: 8, y: -8)
                        .transition(.scale(scale: 0.2).combined(with: .opacity))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 4))
        .shake(shakes[key] ?? 0)
        .disabled(!canEdit)
        .accessibilityLabel(Text(key.title))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("priorities.\(key.rawValue)")
    }

    private var counter: some View {
        HStack(spacing: Space.sm) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(index < selected.count ? Palette.accent : Palette.fill)
                    .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
                    .frame(width: 40, height: 16)
            }
            Text("\(selected.count) no 3")
                .font(.vCardTitle)
                .monospacedDigit()
                .rollingNumber()
                .padding(.leading, Space.xs)
        }
        .animation(Motion.pop, value: selected.count)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Izvēlēti \(selected.count) no 3"))
        .accessibilityIdentifier("priorities.counter")
    }

    private func sync() {
        guard let household = model.household, loadedFor != household.id else { return }
        selected = household.settings.selectedPriorities
        loadedFor = household.id
    }

    private func toggle(_ key: PriorityKey) {
        if let index = selected.firstIndex(of: key) {
            _ = withAnimation(Motion.pop) { selected.remove(at: index) }
        } else if selected.count >= 3 {
            // As in 00c (H-04): a 4th pick shakes ±6 pt × 3 with a `.warning`, not `.error`.
            withAnimation(.linear(duration: 0.45)) { shakes[key, default: 0] += 1 }
            Haptics.warning()
            return
        } else {
            withAnimation(Motion.pop) { selected.append(key) }
        }
        Haptics.selection()
        guard var updated = model.household?.settings else { return }
        updated.setSelectedPriorities(selected)
        Task { await model.updateHousehold(settings: updated) }
    }
}

// MARK: - Cik patīk gatavot

struct CookingLoveView: View {
    @Environment(AppModel.self) private var model

    init() {}

    private var current: CookingLove { model.household?.settings.cookingLove ?? .fine }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                StickerGroup {
                    ForEach(Array(CookingLove.allCases.enumerated()), id: \.element) { index, love in
                        if index > 0 { DashedDivider() }
                        row(love)
                    }
                }
                .padding(.top, Space.md)
                .riseIn(0)
                SettingsFooter(text: model.isAdmin
                               ? "No tā atkarīgs, cik sarežģītas idejas piedāvāsim."
                               : "Mainīt var administrators.")
            }
            .padding(.bottom, Space.xxl)
        }
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle("Cik patīk gatavot")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .virtuveNavBar()
        .sensoryFeedback(.selection, trigger: current)
    }

    private func row(_ love: CookingLove) -> some View {
        let on = current == love
        return Button { choose(love) } label: {
            HStack(spacing: Space.sm) {
                Text(love.title).font(.vBody).foregroundStyle(Palette.ink)
                Spacer(minLength: Space.xs)
                if on {
                    Image(systemName: "checkmark")
                        .font(.headline.weight(.black))
                        .foregroundStyle(Palette.freshText)
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                }
            }
            .padding(.horizontal, Space.md)
            .frame(minHeight: Size.rowMin)
            .contentShape(Rectangle())
            .animation(Motion.pop, value: on)
        }
        .buttonStyle(.plain)
        .disabled(!model.isAdmin)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("cookingLove.\(love.rawValue)")
    }

    private func choose(_ love: CookingLove) {
        guard var updated = model.household?.settings, updated.cookingLove != love else { return }
        updated.cookingLove = love
        Task { await model.updateHousehold(settings: updated) }
    }
}

// MARK: - Virtuves aprīkojums

struct EquipmentView: View {
    @Environment(AppModel.self) private var model
    @State private var selected: Set<String> = []
    @State private var loadedFor: String?

    init() {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                StickerGroup {
                    ForEach(Array(EquipmentKey.allCases.enumerated()), id: \.element) { index, key in
                        if index > 0 { DashedDivider() }
                        row(key)
                    }
                }
                .padding(.top, Space.md)
                .riseIn(0)
                SettingsFooter(text: model.isAdmin
                               ? "Idejās izmantosim tikai to, kas tev ir virtuvē."
                               : "Mainīt var administrators.")
            }
            .padding(.bottom, Space.xxl)
        }
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle("Virtuves aprīkojums")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .virtuveNavBar()
        .onAppear { sync() }
        .onChange(of: model.householdID) { _, _ in sync() }
    }

    private func row(_ key: EquipmentKey) -> some View {
        let on = selected.contains(key.rawValue)
        return Button { toggle(key) } label: {
            HStack(spacing: Space.sm) {
                ChunkyCheckbox(isOn: on, size: 28)
                Text(key.title).font(.vBody).foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.md)
            .frame(minHeight: Size.rowMin)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.isAdmin)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("equipment.\(key.rawValue)")
    }

    private func sync() {
        guard let household = model.household, loadedFor != household.id else { return }
        selected = Set(household.settings.equipment)
        loadedFor = household.id
    }

    private func toggle(_ key: EquipmentKey) {
        if selected.contains(key.rawValue) { selected.remove(key.rawValue) } else { selected.insert(key.rawValue) }
        guard var updated = model.household?.settings else { return }
        // Keep the display order stable on the wire.
        updated.equipment = EquipmentKey.allCases.map(\.rawValue).filter { selected.contains($0) }
        Task { await model.updateHousehold(settings: updated) }
    }
}

// MARK: - Helpers

private struct SettingsSectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.vSection)
            .padding(.horizontal, Space.lg + 4)
            .padding(.top, Space.lg)
            .padding(.bottom, Space.sm)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct SettingsFooter: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.vCaption)
            .foregroundStyle(Palette.label2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Space.lg + 4)
            .padding(.top, Space.sm)
    }
}

/// Settings row that turns into an inline text field when tapped (Vārds, Nosaukums).
/// Saves on return, on "Saglabāt" or when the field loses focus.
private struct SettingsInlineEditRow: View {
    let systemImage: String
    let tint: Color
    let title: String
    let value: String
    let editable: Bool
    let identifier: String
    let onSave: (String) -> Void

    // Not `private`: keeps the synthesized memberwise init usable from SettingsView.
    @State var editing = false
    @State var text = ""
    @FocusState var focused: Bool

    var body: some View {
        if editing {
            HStack(spacing: Space.sm) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 36, height: 36)
                    .sticker(tint, radius: 11, shadow: 0)
                TextField(title, text: $text)
                    .font(.vBody)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(commit)
                    .accessibilityIdentifier(identifier + ".field")
                Button("Saglabāt", action: commit)
                    .font(.vSub.weight(.black))
                    .foregroundStyle(Palette.freshText)
                    .disabled(text.trimmed.isEmpty)
            }
            .padding(.horizontal, Space.md)
            .frame(minHeight: Size.rowMin)
            .task {
                try? await Task.sleep(nanoseconds: 120_000_000)
                focused = true
            }
            .onChange(of: focused) { wasFocused, isFocused in
                if wasFocused && !isFocused { commit() }
            }
        } else {
            Button {
                text = value
                editing = true
            } label: {
                StickerRow(systemImage: systemImage, tint: tint, title: title,
                           value: value.isEmpty ? "—" : value, chevron: editable)
            }
            .buttonStyle(.plain)
            .disabled(!editable)
            .accessibilityIdentifier(identifier)
        }
    }

    private func commit() {
        guard editing else { return }
        let trimmed = text.trimmed
        editing = false
        if !trimmed.isEmpty && trimmed != value { onSave(trimmed) }
    }
}

private enum SettingsCopy {
    /// Short value for the "Cik patīk gatavot" row.
    static func cookingShort(_ love: CookingLove) -> String {
        switch love {
        case .love: "Patīk"
        case .fine: "Normāli"
        case .duty: "Jo vajag"
        case .minimal: "Vienkāršāk"
        }
    }
}

private enum PrioritiesStyle {
    static func color(_ key: PriorityKey) -> Color {
        switch key {
        case .fast: Palette.lemon
        case .cheap: Palette.mint
        case .healthy: Palette.mint
        case .high_protein: Palette.tomato
        case .tasty: Palette.pink
        case .low_effort: Palette.sky
        case .use_leftovers: Palette.accent
        case .reduce_waste: Palette.grape
        }
    }
}

/// Sign in with Apple nonce: the RAW value goes to Supabase, its SHA-256 to Apple.
private enum SettingsNonce {
    static func random(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in charset[Int.random(in: 0..<charset.count, using: &generator)] })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
