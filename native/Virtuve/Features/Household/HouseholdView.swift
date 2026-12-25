//  HouseholdView.swift — 10a Mēs ("Mūsu komanda"): household title (a switcher Menu when the
//  user has several households), settings gear, member cards → 10d, two big invite tiles
//  (Uzaicināt pieaugušo → 10c sheet, Pievienot bērnu → child sheet). No household → 10g.
//  Also holds the small shared pieces of the Household area (`HouseholdTag`, `HouseholdStyle`).

import SwiftUI

struct HouseholdView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var retrying = false
    /// The second invite sticker starts wiggling later, so the two never move in sync (A-10).
    @State private var secondWiggle = false

    init() {}

    var body: some View {
        Group {
            if let household = model.household, !household.members.isEmpty {
                content(household)
            } else if model.household == nil && model.loadState == .failed {
                VStack(spacing: 0) {
                    ScreenHeader(title: "Mēs")
                    ErrorState(isRetrying: retrying) { retry() }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if model.isLoadingHousehold || model.household != nil {
                // Household known but not loaded yet: member-card-shaped placeholders, not 10g.
                VStack(alignment: .leading, spacing: 0) {
                    ScreenHeader(title: model.household?.name ?? "Mēs")
                    SkeletonRows(count: 3, rowHeight: 104, showsAvatar: true)
                        .padding(.horizontal, Space.md)
                        .padding(.top, Space.xs)
                    Spacer(minLength: 0)
                }
                .task { if model.household != nil { await model.reload(.members) } }
            } else {
                VStack(spacing: 0) {
                    ScreenHeader(title: "Mēs") {
                        // The only way back to "Sign in with Apple" (after signing out or when the
                        // sign-in ended) and to deleting the account while there is no home.
                        RoundButton(systemImage: "gearshape", accessibilityLabel: "Iestatījumi", size: 52) {
                            router.push(.settings, on: .household)
                        }
                        .accessibilityIdentifier("household.settings")
                    }
                    NoHouseholdView(color: Palette.grape)
                }
            }
        }
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle("Mēs")
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: content

    private func content(_ household: Household) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                header(household)
                    .riseIn(0)
                nameNudge
                    .riseIn(1)
                VStack(spacing: Space.md) {
                    ForEach(Array(household.members.enumerated()), id: \.element.id) { index, member in
                        memberCard(member).riseIn(index + 2)
                    }
                }
                .padding(.horizontal, Space.md)
                inviteTiles
                    .riseIn(household.members.count + 2)
                Text("Pieaugušie pievienojas ar ielūguma kodu. Bērniem konts nav vajadzīgs.")
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Space.xl)
                    .padding(.top, Space.xs)
                    .riseIn(household.members.count + 3)
            }
            .padding(.bottom, Space.xl)
        }
        .refreshable { await model.reload(.members) }
    }

    private func header(_ household: Household) -> some View {
        HStack(alignment: .top, spacing: Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text("MŪSU KOMANDA")
                    .font(.vCaption)
                    .tracking(0.4)
                    .foregroundStyle(Palette.label2)
                titleView(household)
            }
            Spacer(minLength: 0)
            RoundButton(systemImage: "gearshape", accessibilityLabel: "Iestatījumi", size: 52) {
                router.push(.settings, on: .household)
            }
            .accessibilityIdentifier("household.settings")
        }
        .padding(.horizontal, Space.lg)
        .padding(.top, Space.xs)
    }

    @ViewBuilder private func titleView(_ household: Household) -> some View {
        if model.households.count > 1 {
            Menu {
                householdMenu
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Text(household.name)
                        .font(.vLargeTitle)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .multilineTextAlignment(.leading)
                    Image(systemName: "chevron.down")
                        .font(.title3.weight(.bold))
                }
                .foregroundStyle(Palette.ink)
            }
            .accessibilityIdentifier("household.title")
            .accessibilityHint(Text("Mainīt mājsaimniecību"))
        } else {
            Text(household.name)
                .font(.vLargeTitle)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("household.title")
        }
    }

    @ViewBuilder private var householdMenu: some View {
        ForEach(model.households) { other in
            Button {
                Task { await model.selectHousehold(other.id) }
            } label: {
                if other.id == model.householdID {
                    Label(other.name, systemImage: "checkmark")
                } else {
                    Text(other.name)
                }
            }
        }
        Divider()
        Button { router.present(.createHousehold) } label: {
            Label("Izveidot jaunu", systemImage: "plus")
        }
        Button { router.present(.joinHousehold(code: nil)) } label: {
            Label("Pievienoties ar kodu", systemImage: "envelope")
        }
    }

    /// Still the server's "Es" placeholder (older builds never asked): nudge to set a real name,
    /// which is what the others see in votes and here.
    @ViewBuilder private var nameNudge: some View {
        if let me = model.me, me.displayName.trimmed == "Es" {
            NavigationLink(value: Route.member(id: me.id)) {
                HStack(spacing: Space.sm) {
                    Image(systemName: "pencil")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 36, height: 36)
                        .sticker(Palette.surface, radius: 11, shadow: 0)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Kā tevi sauc?").font(.vCardTitle)
                        Text("Mājinieki tevi redz kā „Es”. Ieraksti savu vārdu.")
                            .font(.vSub)
                            .foregroundStyle(Palette.label2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.headline.weight(.bold))
                }
                .foregroundStyle(Palette.ink)
                .padding(Space.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .sticker(Palette.lemonSoft)
                .contentShape(Rectangle())
            }
            .buttonStyle(ChunkyPressStyle(shadow: 4))
            .padding(.horizontal, Space.md)
            .accessibilityIdentifier("household.nameNudge")
        }
    }

    // MARK: member cards

    private func memberCard(_ member: Member) -> some View {
        let isMe = member.userId != nil && member.userId == model.userID
        return NavigationLink(value: Route.member(id: member.id)) {
            HStack(spacing: Space.md) {
                MemberAvatar(initial: member.initial, color: model.color(for: member), size: 56)
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: Space.xs) {
                        Text(member.displayName)
                            .font(.vCardTitle)
                            .lineLimit(1)
                        if isMe { HouseholdMePill() }
                    }
                    FlowLayout(spacing: 6) {
                        HouseholdTag(text: member.role.title, fill: HouseholdStyle.roleFill(member.role))
                        HouseholdTag(text: member.portion.phrase.capitalizedFirst, fill: Palette.surface)
                        if member.hasAllergies {
                            HouseholdTag(text: "Alerģija", systemImage: "exclamationmark.triangle.fill", fill: Palette.tomatoSoft)
                        }
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Palette.ink)
            }
            .foregroundStyle(Palette.ink)
            .padding(Space.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sticker()
            .contentShape(Rectangle())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 4))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(HouseholdStyle.summary(member, isMe: isMe)))
        .accessibilityIdentifier("household.member.\(member.displayName)")
    }

    // MARK: invite tiles

    private var inviteTiles: some View {
        HStack(spacing: Space.md) {
            inviteTile(title: "Uzaicināt pieaugušo", systemImage: "envelope", fill: Palette.grape,
                       id: "household.invite", wiggles: true) {
                router.present(.invite)
            }
            inviteTile(title: "Pievienot bērnu", systemImage: "figure.child", fill: Palette.mint,
                       id: "household.addChild", wiggles: secondWiggle) {
                router.present(.addChild)
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.xs)
        // Offset phase: the wiggle loop is 2.6 s, start the second one half a cycle later.
        .task {
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            guard !Task.isCancelled else { return }
            secondWiggle = true
        }
        .onDisappear { secondWiggle = false }
    }

    private func inviteTile(title: String, systemImage: String, fill: Color, id: String, wiggles: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Space.md) {
                Image(systemName: systemImage)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 60, height: 60)
                    .sticker(Palette.surface, radius: 18, shadow: 3)
                    .rotationEffect(.degrees(-5))
                    .wiggle(isActive: wiggles)
                Text(title)
                    .font(.vCardTitle)
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(Space.md)
            .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
            .sticker(fill)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 4))
        .accessibilityIdentifier(id)
    }

    private func retry() {
        retrying = true
        Task {
            await model.loadHouseholds()
            retrying = false
        }
    }
}

// MARK: - Shared pieces of the Household area

enum HouseholdStyle {
    static func roleFill(_ role: MemberRole) -> Color {
        switch role {
        case .admin: Palette.saffronSoft
        case .member: Palette.skySoft
        case .child: Palette.mintSoft
        }
    }

    /// VoiceOver line: "Līva, Bērns · maza porcija · alerģija".
    static func summary(_ member: Member, isMe: Bool) -> String {
        var text = member.displayName + (isMe ? ", tu" : "")
        text += ", \(member.role.title) · \(member.portion.phrase)"
        if member.hasAllergies { text += " · alerģija" }
        return text
    }
}

/// Outlined capsule tag ("Administrators", "Vidēja porcija", "⚠ Alerģija", "bez konta").
struct HouseholdTag: View {
    let text: String
    var systemImage: String? = nil
    var fill: Color = Palette.surface

    var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage).font(.caption.weight(.bold))
            }
            Text(text)
        }
        .font(.vSub)
        .foregroundStyle(Palette.ink)
        .lineLimit(1)
        .padding(.horizontal, Space.sm)
        .frame(height: 30)
        .background(fill, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)   // one line in a 30 pt capsule: larger ran out of the card
    }
}

/// Black "TU" pill next to my own name.
struct HouseholdMePill: View {
    var body: some View {
        Text("TU")
            .font(.vCaption)
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Palette.ink, in: Capsule())
            .accessibilityLabel(Text("Tu"))
    }
}
