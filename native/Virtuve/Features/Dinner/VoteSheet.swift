//  VoteSheet.swift — 03 Balsojums. 03a open vote (Gribu! / Der / Nē per dish, leader tag,
//  "Izvēlēties: <leader>") → 03b decided: full-screen lemon "Sakrita!" (match) or
//  "Izvēlējās …" (manual pick). Polls every 3 s while open and reloads on realtime changes.

import SwiftUI

struct VoteSheet: View {
    let sessionID: String

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var session: VoteSession?
    @State private var failed = false
    @State private var retrying = false
    /// Optimistic choices (recipe id → my vote) while the request is in flight.
    @State private var pending: [String: VoteChoice] = [:]
    @State private var closing = false
    @State private var closedByMe = false
    @State private var syncedTonight: String?

    var body: some View {
        NavigationStack {
            content
                .toolbar(.hidden, for: .navigationBar)
                .navigationTitle("Balsojums")
                .withRoutes()
        }
        .task { await pollLoop() }
        .onChange(of: model.activeVote) { _, _ in
            Task { await load() }
        }
    }

    @ViewBuilder private var content: some View {
        if let v = shown {
            if v.isOpen {
                openView(v).transition(.opacity)
            } else {
                DinnerVoteDecidedView(session: v,
                                      chooserName: closedByMe ? (model.me?.displayName ?? model.profile?.displayName) : nil,
                                      onClose: { dismiss() })
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
            }
        } else if failed {
            VStack(spacing: 0) {
                closeRow
                Spacer()
                ErrorState(isRetrying: retrying) { retry() }
                Spacer()
            }
        } else {
            // First load: skeleton vote cards instead of a spinner on an empty page.
            VStack(spacing: 0) {
                closeRow
                VStack(spacing: Space.lg) {
                    SkeletonCard(imageHeight: 0)
                    SkeletonCard(imageHeight: 0)
                    SkeletonCard(imageHeight: 0)
                }
                .padding(.horizontal, Space.md)
                .padding(.top, Space.xl)
                Spacer(minLength: 0)
            }
            .accessibilityIdentifier("vote.loading")
        }
    }

    private var closeRow: some View {
        HStack {
            RoundButton(systemImage: "xmark", accessibilityLabel: "Aizvērt") { dismiss() }
                .accessibilityIdentifier("vote.close")
            Spacer()
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.md)
    }

    // MARK: 03a

    private func openView(_ v: VoteSession) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                openHeader(v)
                Text("Balsojam!")
                    .font(.vLargeTitle)
                    .padding(.horizontal, Space.lg)
                    .padding(.top, Space.md)
                    .accessibilityAddTraits(.isHeader)
                    .riseIn(0)
                Text(subtitle(v))
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Space.lg)
                    .padding(.top, 2)
                    .riseIn(1)
                VStack(spacing: Space.lg + 4) {
                    ForEach(Array(v.recipes.enumerated()), id: \.element.id) { i, r in
                        DinnerVoteCard(recipe: r,
                                       index: i,
                                       myChoice: v.myChoice(model.userID, recipeID: r.id),
                                       tallies: v.votes(for: r.id),
                                       isLeader: v.leaderID == r.id) { choice in
                            cast(choice, on: r)
                        }
                        .riseIn(i + 2)
                    }
                }
                .padding(.horizontal, Space.md)
                .padding(.top, Space.xl)
            }
            .padding(.bottom, Space.lg)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) { pickBar(v) }
    }

    private func openHeader(_ v: VoteSession) -> some View {
        let counts = voteCounts(v)
        return HStack {
            RoundButton(systemImage: "xmark", accessibilityLabel: "Aizvērt") { dismiss() }
                .accessibilityIdentifier("vote.close")
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "person.2").font(.system(size: 13, weight: .black))
                Text("\(counts.voted) no \(counts.total) nobalsoja").rollingNumber()
            }
            .font(.vSub)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(Palette.skySoft, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.md)
    }

    private func pickBar(_ v: VoteSession) -> some View {
        let leader = v.leaderID.flatMap { id in v.recipes.first { $0.id == id } }
        let title = leader.map { "Izvēlēties: \($0.title)" } ?? "Izvēlēties"
        return BottomActionBar {
            Button { pick(v, leader) } label: {
                VButtonLabel(title: title, systemImage: "trophy", isLoading: closing)
                    .lineLimit(1)
                    .padding(.horizontal, Space.sm)
            }
            .buttonStyle(.vPrimary)
            .disabled(leader == nil || closing)
            .accessibilityIdentifier("vote.pick")
            Text("Ja visi izvēlas „Gribu” vienam ēdienam, tas tiek izvēlēts automātiski.")
                .font(.vCaption)
                .foregroundStyle(Palette.label3)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: derived

    /// Server session with my in-flight votes applied on top (optimistic UI).
    private var shown: VoteSession? {
        guard var v = session else { return nil }
        guard let me = model.userID, !pending.isEmpty else { return v }
        let myName = model.me?.displayName ?? model.profile?.displayName ?? ""
        for (rid, choice) in pending {
            v.votes.removeAll { $0.voter == me && $0.recipeId == rid }
            v.votes.append(VoteTally(voter: me, voterName: myName, recipeId: rid, choice: choice))
        }
        return v
    }

    /// People who can vote: members eating tonight with an account.
    private var voters: [Member] { model.eatersTonight.filter { $0.userId != nil } }

    private func voteCounts(_ v: VoteSession) -> (voted: Int, total: Int) {
        let ids = v.voterIDs
        let total = max(voters.count, ids.count)
        return (min(ids.count, total), total)
    }

    private func subtitle(_ v: VoteSession) -> String {
        let starter: String
        if v.createdBy == model.userID {
            starter = "Tu sāki"
        } else {
            starter = "\(model.memberByUser(v.createdBy)?.displayName ?? "Kāds") sāka"
        }
        var parts = [starter]
        let ids = v.voterIDs
        let waiting = voters.filter { !ids.contains($0.userId ?? "") }
        let others = waiting.filter { $0.userId != model.userID }
        if waiting.isEmpty {
            parts.append("visi nobalsoja")
        } else if others.isEmpty {
            parts.append("tava kārta balsot")
        } else {
            parts.append("gaidām " + DinnerLatvian.list(others.map { DinnerLatvian.accusative($0.displayName) }))
        }
        for m in model.members where !model.isHomeTonight(m) {
            parts.append("\(m.displayName) šovakar neēd")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: loading & live updates

    private func pollLoop() async {
        await load()
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if Task.isCancelled { break }
            if session?.isOpen == false { break }
            await load()
        }
    }

    private func load() async {
        do {
            let v = try await model.backend.getVote(sessionID)
            apply(v)
        } catch {
            if session == nil { failed = true }
        }
    }

    private func retry() {
        retrying = true
        Task {
            await load()
            retrying = false
            if session != nil { failed = false }
        }
    }

    private func apply(_ v: VoteSession) {
        let sawItOpen = session?.isOpen == true
        withAnimation(Motion.standard) {
            session = v
            failed = false
        }
        // The decided dish becomes tonight's dish (the backend usually does it already).
        if !v.isOpen, let r = v.chosenRecipe, syncedTonight != r.id {
            syncedTonight = r.id
            // Opening an already decided vote again (e.g. from its notification) must not throw out
            // a dinner that was changed since; it only fills a still empty evening.
            if model.tonightRecipeID != r.id, sawItOpen || model.isUndecided(Day.todayISO) {
                Task { await model.setTonightDish(r) }
            }
        }
    }

    // MARK: actions

    private func cast(_ choice: VoteChoice, on recipe: Recipe) {
        guard let v = session, v.isOpen else { return }
        withAnimation(Motion.pop) { pending[recipe.id] = choice }
        Task {
            do {
                let updated = try await model.backend.castVote(v.id, recipeID: recipe.id, choice: choice)
                if pending[recipe.id] == choice { pending[recipe.id] = nil }   // a newer tap is still on its way
                apply(updated)
                if !updated.isOpen { await model.reload(.vote) }
            } catch {
                if pending[recipe.id] == choice { withAnimation(Motion.pop) { pending[recipe.id] = nil } }
                model.failToast("Balss netika saglabāta. Pamēģini vēlreiz.")
            }
        }
    }

    private func pick(_ v: VoteSession, _ leader: Recipe?) {
        guard let leader, !closing else { return }
        closing = true
        Task {
            do {
                let updated = try await model.backend.closeVote(v.id, recipeID: leader.id)
                closedByMe = true
                apply(updated)
                await model.reload(.vote)
            } catch {
                model.failToast()
            }
            closing = false
        }
    }
}

// MARK: - 03a vote card

private struct DinnerVoteCard: View {
    let recipe: Recipe
    let index: Int
    let myChoice: VoteChoice?
    let tallies: [VoteTally]
    let isLeader: Bool
    let onVote: (VoteChoice) -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            NavigationLink(value: Route.recipe(id: recipe.id)) { header }
                .buttonStyle(.plain)
                .accessibilityIdentifier("vote.recipe.\(index)")
            HStack(spacing: Space.sm) {
                ForEach(VoteChoice.allCases, id: \.self) { c in choiceButton(c) }
            }
            if tallies.isEmpty {
                Text("Gaidām balsis…").font(.vCaption).foregroundStyle(Palette.label3)
            }
        }
        .padding(Space.md)
        .padding(.bottom, 3)
        .sticker(isLeader ? Palette.bg : Palette.surface)
        .overlay(alignment: .topTrailing) {
            if isLeader { leaderTag }
        }
        .animation(Motion.pop, value: isLeader)
    }

    private var header: some View {
        HStack(spacing: Space.md) {
            RecipeImage(url: recipe.imageURL, title: recipe.title)
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
                .rotationEffect(.degrees(-3))
            VStack(alignment: .leading, spacing: 2) {
                Text(recipe.title)
                    .font(.vSection)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(meta).font(.vSub).foregroundStyle(Palette.label2)
            }
            Spacer(minLength: Space.xxs)
            voterAvatars
        }
        .contentShape(Rectangle())
    }

    private var meta: String {
        let split = DinnerRecipeMath.split(recipe, haveNames: model.haveNames)
        let total = split.have.count + split.missing.count
        let time = RecipeInfo.minutes(recipe.timeTotalMin)
        return total > 0 ? "\(time) · Ir \(split.have.count) no \(total)" : time
    }

    private var voterAvatars: some View {
        HStack(spacing: -10) {
            ForEach(Array(tallies.enumerated()), id: \.offset) { _, t in
                MemberAvatar(initial: initial(for: t), color: model.color(forUser: t.voter), size: 34)
                    .overlay(alignment: .bottomTrailing) {
                        Circle().fill(t.choice.color)
                            .frame(width: 14, height: 14)
                            .overlay(Circle().strokeBorder(Palette.ink, lineWidth: 1.5))
                            .offset(x: 3, y: 3)
                    }
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(Motion.pop, value: tallies.count)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(tallies.map { "\($0.voterName): \($0.choice.title)" }.joined(separator: ", ")))
    }

    private func initial(for t: VoteTally) -> String {
        if let m = model.memberByUser(t.voter) { return m.initial }
        return String(t.voterName.trimmed.prefix(1)).uppercased()
    }

    private func choiceButton(_ c: VoteChoice) -> some View {
        let on = myChoice == c
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button { onVote(c) } label: {
            Text(c.title)
                .font(.vBody)
                .foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(on ? c.color : Palette.surface, in: shape)
                .overlay(shape.strokeBorder(Palette.ink, lineWidth: Size.outline))
                .background(shape.fill(Palette.ink).offset(y: on ? 1 : 4))
                .offset(y: on ? 3 : 0)
                .contentShape(Rectangle())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 4))
        .animation(Motion.pop, value: on)
        .sensoryFeedback(.selection, trigger: on) { _, now in now }
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("vote.\(index).\(c.rawValue)")
    }

    private var leaderTag: some View {
        Label("Līderis", systemImage: "trophy.fill")
            .font(.vCaption)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Palette.lemon, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
            .rotationEffect(.degrees(-4))
            .offset(x: -14, y: -16)
            .transition(.scale.combined(with: .opacity))
    }
}

// MARK: - 03b decided

private struct DinnerVoteDecidedView: View {
    let session: VoteSession
    /// Set when I picked manually ("Izvēlējās Anna"). The session has no "closed by" field.
    let chooserName: String?
    let onClose: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    /// Bumped on each confetti burst; the fresh `.id` makes ConfettiView play again.
    @State private var party = 0
    @State private var adding = false
    @State private var added = false

    var body: some View {
        ZStack {
            Palette.lemon.ignoresSafeArea()
            if let r = session.chosenRecipe {
                decided(r)
            } else {
                noPick
            }
            if party > 0 {
                ConfettiView().id(party).ignoresSafeArea().allowsHitTesting(false)
            }
        }
        .onAppear {
            if session.isMatch && party == 0 {
                party += 1
                Haptics.success()
            }
        }
    }

    private var closeRow: some View {
        HStack {
            RoundButton(systemImage: "xmark", accessibilityLabel: "Aizvērt", action: onClose)
                .accessibilityIdentifier("vote.close")
            Spacer()
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.md)
    }

    private var title: String {
        if session.isMatch { return "Sakrita!" }
        if let chooserName, !chooserName.isEmpty { return "Izvēlējās \(chooserName)" }
        return "Izvēlēts!"
    }

    private var subtitle: String {
        session.isMatch ? "Visi gribēja vienu un to pašu" : "Balsojums noslēgts — šovakar ēdam šo"
    }

    private func decided(_ r: Recipe) -> some View {
        let missing = DinnerRecipeMath.split(r, haveNames: model.haveNames).missing
        return ScrollView {
            VStack(spacing: 0) {
                closeRow
                Image(systemName: "trophy")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 96, height: 96)
                    .sticker(Palette.surface, radius: 30)
                    .rotationEffect(.degrees(-6))
                    .popIn(delay: 0.1)
                    .padding(.top, Space.xs)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .multilineTextAlignment(.center)
                    .rotationEffect(.degrees(-3))
                    .dinnerStampSlam(delay: 0.2)
                    .padding(.top, Space.lg)
                    .padding(.horizontal, Space.lg)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("vote.decided")
                Text(subtitle)
                    .font(.vBody)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Space.lg)
                    .padding(.top, Space.xs)
                    .riseIn(2)
                NavigationLink(value: Route.recipe(id: r.id)) { dishCard(r, missing: missing) }
                    .buttonStyle(ChunkyPressStyle(shadow: 4))
                    .padding(.horizontal, Space.md)
                    .padding(.top, Space.xl)
                    .dealIn(1)
            }
            .padding(.bottom, Space.lg)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) { actions(r, missing: missing) }
    }

    private func dishCard(_ r: Recipe, missing: [RecipeIngredient]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            RecipeImage(url: r.imageURL, title: r.title)
                .frame(height: 210)
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.ink).frame(height: 2) }
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("ŠOVAKAR ĒDAM").font(.vCaption).foregroundStyle(Palette.label2).tracking(0.4)
                Text(r.title)
                    .font(.vTitle)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                FlowLayout(spacing: Space.xs) {
                    DinnerMetaPill(systemImage: "clock", text: RecipeInfo.minutes(r.timeTotalMin))
                    if !missing.isEmpty {
                        DinnerMetaPill(systemImage: "cart", text: DinnerRecipeMath.buyText(missing), fill: Palette.lemonSoft)
                    }
                }
                .padding(.top, Space.xxs)
            }
            .padding(Space.md)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .sticker()
        .rotationEffect(.degrees(-1.5))
    }

    private func actions(_ r: Recipe, missing: [RecipeIngredient]) -> some View {
        BottomActionBar(background: Palette.lemon) {
            Button { router.startCooking(recipeID: r.id) } label: {
                VButtonLabel(title: "Gatavojam!", systemImage: "flame")
            }
            .buttonStyle(.vSecondary)
            .accessibilityIdentifier("vote.cook")
            .breathe()
            if !missing.isEmpty {
                Button { addMissing(r) } label: {
                    VButtonLabel(title: added ? "Pievienots pirkumiem" : "Pievienot trūkstošo pirkumiem",
                                 systemImage: added ? "checkmark" : "cart", isLoading: adding)
                }
                .buttonStyle(.vSecondary)
                .disabled(adding || added)
                .accessibilityIdentifier("vote.addMissing")
            }
        }
    }

    private var noPick: some View {
        VStack(spacing: 0) {
            closeRow
            Spacer()
            EmptyState(title: "Balsojums noslēgts", systemImage: "checkmark.circle",
                       message: "Šoreiz neviens ēdiens netika izvēlēts.", color: Palette.surface) {
                Button(action: onClose) { VButtonLabel(title: "Aizvērt") }
                    .buttonStyle(.vSecondary)
            }
            Spacer()
        }
    }

    private func addMissing(_ r: Recipe) {
        guard !adding else { return }
        adding = true
        Task {
            await model.addMissingToShopping(r)
            adding = false
            if model.toastMessage?.isError != true {
                withAnimation(Motion.pop) { added = true }
            }
        }
    }
}
