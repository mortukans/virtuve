//  MemberView.swift — 10d Mājinieks: one member's profile as an editable draft.
//  Porcija / Parasti ēd mājās / Loma (admins, not self), tag editors (Garšo, Negaršo,
//  Neēd nekad, Alerģija), Uzturs chips, admin "Noņemt {Name} no mājas".
//  Saglabāt (toolbar) writes one MemberPatch; leaving with changes asks "Saglabāt izmaiņas?".
//  Non-admins viewing someone else see everything read-only.

import SwiftUI

struct MemberView: View {
    let memberID: String

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Member?
    @State private var original: Member?
    @State private var saving = false
    @State private var confirmLeave = false
    @State private var confirmRemove = false

    init(memberID: String) {
        self.memberID = memberID
    }

    // MARK: derived

    private var live: Member? { model.member(memberID) }
    private var subject: Member? { draft ?? live }
    private var isMe: Bool {
        guard let user = subject?.userId else { return false }
        return user == model.userID
    }
    private var canEdit: Bool { isMe || model.isAdmin }
    private var hasChanges: Bool {
        guard let draft, let original else { return false }
        return draft != original
    }

    // MARK: body

    var body: some View {
        Group {
            if let member = draft {
                content(member)
            } else if live == nil && model.loadState != .loading {
                EmptyState(title: "Mājinieks nav atrasts", systemImage: "person.crop.circle.badge.questionmark",
                           message: "Iespējams, viņš vairs nav šajā mājsaimniecībā.", color: Palette.grape) {
                    EmptyView()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: Space.lg) {
                    Circle().fill(Palette.fillStrong).frame(width: 88, height: 88)
                    SkeletonRows(count: 4, rowHeight: Size.rowMin, showsAvatar: false)
                        .padding(.horizontal, Space.md)
                    Spacer(minLength: 0)
                }
                .padding(.top, Space.xs)
                .accessibilityHidden(true)
            }
        }
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle(subject?.displayName ?? "Mājinieks")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(.visible, for: .navigationBar)
        .virtuveNavBar()
        .toolbar { toolbarContent }
        .onAppear { syncDraft() }
        .onChange(of: live) { _, _ in syncFromServer() }
        .confirmationDialog("Saglabāt izmaiņas?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Saglabāt") {
                Task { if await save() { dismiss() } }
            }
            Button("Atmest", role: .destructive) { dismiss() }
            Button("Atcelt", role: .cancel) {}
        }
    }

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            RoundButton(systemImage: "chevron.left", accessibilityLabel: "Atpakaļ", size: 40) { back() }
                .accessibilityIdentifier("member.back")
        }
        ToolbarItem(placement: .topBarTrailing) {
            if canEdit && draft != nil {
                if saving {
                    ProgressView()
                } else {
                    Button("Saglabāt") { Task { await save() } }
                        .font(.vBody.weight(.black))
                        .foregroundStyle(Palette.freshText)
                        .disabled(!hasChanges)
                        .opacity(hasChanges ? 1 : 0.4)
                        .accessibilityIdentifier("member.save")
                }
            }
        }
    }

    private func content(_ member: Member) -> some View {
        ScrollView {
            VStack(spacing: Space.lg) {
                header(member)
                basicsGroup(member).riseIn(1)
                foodGroup(member).riseIn(2)
                dietGroup(member).riseIn(3)
                if model.isAdmin && !isMe {
                    removeGroup(member).riseIn(4)
                }
            }
            .padding(.top, Space.xs)
            .padding(.bottom, Space.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: header

    private func header(_ member: Member) -> some View {
        VStack(spacing: Space.sm) {
            MemberAvatar(initial: member.initial, color: model.color(for: member), size: 88)
                .popIn()
            HStack(spacing: Space.xs) {
                Text(member.displayName)
                    .font(.vTitle)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                if isMe { HouseholdMePill() }
            }
            .riseIn(0)
            HStack(spacing: Space.xs) {
                HouseholdTag(text: member.role.title, fill: HouseholdStyle.roleFill(member.role))
                if member.userId == nil {
                    HouseholdTag(text: "bez konta", fill: Palette.surface)
                }
            }
            .riseIn(0)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: groups

    private func basicsGroup(_ member: Member) -> some View {
        StickerGroup {
            if canEdit {
                nameRow
                DashedDivider()
            }
            HStack(spacing: Space.sm) {
                Text("Porcija").font(.vBody)
                Spacer(minLength: Space.xs)
                StickerSegmented(options: Portion.allCases.map { ($0, $0.short) }, selection: field(\.portion, .normal))
                    .frame(width: 230)
                    .disabled(!canEdit)
                    .accessibilityIdentifier("member.portion")
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            DashedDivider()
            StickerToggleRow(title: "Parasti ēd mājās", isOn: field(\.eatsByDefault, true))
                .disabled(!canEdit)
                .accessibilityIdentifier("member.eatsByDefault")
            if showsRolePicker(member) {
                DashedDivider()
                roleRow(member)
            }
        }
    }

    /// "Vārds" — what everyone sees on Mēs and in votes (fixes the "Es" placeholder).
    private var nameRow: some View {
        HStack(spacing: Space.sm) {
            Text("Vārds").font(.vBody)
            Spacer(minLength: Space.xs)
            TextField(isMe ? "Tavs vārds" : "Vārds", text: nameBinding)
                .font(.vBody)
                .foregroundStyle(Palette.label2)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .accessibilityLabel(Text("Vārds"))
                .accessibilityIdentifier("member.name")
        }
        .padding(.horizontal, Space.md)
        .frame(minHeight: Size.rowMin)
    }

    private var nameBinding: Binding<String> {
        Binding(
            get: { draft?.displayName ?? "" },
            set: { newValue in draft?.displayName = String(newValue.prefix(40)) }
        )
    }

    private func showsRolePicker(_ member: Member) -> Bool {
        guard model.isAdmin, !isMe, member.userId != nil else { return false }
        return (original?.role ?? member.role) != .child
    }

    private func roleRow(_ member: Member) -> some View {
        Menu {
            Picker("Loma", selection: field(\.role, .member)) {
                Text(MemberRole.admin.title).tag(MemberRole.admin)
                Text(MemberRole.member.title).tag(MemberRole.member)
            }
        } label: {
            StickerRow(systemImage: "person.badge.key", tint: Palette.saffronSoft, title: "Loma", value: member.role.title)
        }
        .tint(Palette.ink)
        .accessibilityIdentifier("member.role")
    }

    private func foodGroup(_ member: Member) -> some View {
        StickerGroup {
            MemberTagEditor(title: "Garšo", tags: member.prefs.likes + member.prefs.cuisines,
                            tint: Palette.mintSoft, editable: canEdit,
                            onAdd: { add($0, to: \.likes) }, onRemove: { removeLike($0) })
            DashedDivider()
            MemberTagEditor(title: "Negaršo", tags: member.prefs.dislikes,
                            tint: Palette.lemonSoft, editable: canEdit,
                            onAdd: { add($0, to: \.dislikes) }, onRemove: { remove($0, from: \.dislikes) })
            DashedDivider()
            MemberTagEditor(title: "Neēd nekad", tags: member.prefs.never,
                            tint: Palette.saffronSoft, editable: canEdit,
                            onAdd: { add($0, to: \.never) }, onRemove: { remove($0, from: \.never) })
            DashedDivider()
            MemberTagEditor(title: "Alerģija — nekad nepiedāvāsim!", titleColor: Palette.dangerText,
                            tags: member.prefs.allergies, kind: .allergy, tint: Palette.tomatoSoft, editable: canEdit,
                            onAdd: { add($0, to: \.allergies) }, onRemove: { remove($0, from: \.allergies) })
        }
    }

    private func dietGroup(_ member: Member) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            GroupCaption(text: "Uzturs")
            StickerGroup {
                FlowLayout(spacing: Space.xs) {
                    ForEach(DietKey.allCases) { key in
                        Chip(title: key.single, isSelected: member.prefs.diet.contains(key.rawValue)) {
                            toggleDiet(key)
                        }
                        .disabled(!canEdit)
                        .accessibilityIdentifier("member.diet.\(key.rawValue)")
                    }
                }
                .padding(Space.md)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func removeGroup(_ member: Member) -> some View {
        StickerGroup {
            Button {
                Haptics.warning()
                confirmRemove = true
            } label: {
                Text("Noņemt \(member.displayName) no mājas")
                    .font(.vBody)
                    .foregroundStyle(Palette.dangerText)
                    .frame(maxWidth: .infinity, minHeight: Size.rowMin)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("member.remove")
        }
        .confirmationDialog("Noņemt \(member.displayName)?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Noņemt", role: .destructive) {
                Task { if await model.removeMember(memberID) { dismiss() } }
            }
            Button("Atcelt", role: .cancel) {}
        }
    }

    // MARK: draft editing

    private func field<T>(_ keyPath: WritableKeyPath<Member, T>, _ fallback: T) -> Binding<T> {
        Binding(
            get: { draft?[keyPath: keyPath] ?? fallback },
            set: { newValue in draft?[keyPath: keyPath] = newValue }
        )
    }

    private func add(_ raw: String, to keyPath: WritableKeyPath<MemberPrefs, [String]>) {
        let tag = raw.trimmed
        guard !tag.isEmpty, var updated = draft else { return }
        guard !updated.prefs[keyPath: keyPath].contains(where: { $0.folded == tag.folded }) else { return }
        updated.prefs[keyPath: keyPath].append(tag)
        withAnimation(Motion.pop) { draft = updated }
        Haptics.selection()
    }

    private func remove(_ tag: String, from keyPath: WritableKeyPath<MemberPrefs, [String]>) {
        guard var updated = draft else { return }
        updated.prefs[keyPath: keyPath].removeAll { $0 == tag }
        withAnimation(Motion.pop) { draft = updated }
    }

    /// "Garšo" shows likes + favourite cuisines; removing drops the tag from both.
    private func removeLike(_ tag: String) {
        guard var updated = draft else { return }
        updated.prefs.likes.removeAll { $0 == tag }
        updated.prefs.cuisines.removeAll { $0 == tag }
        withAnimation(Motion.pop) { draft = updated }
    }

    private func toggleDiet(_ key: DietKey) {
        guard var updated = draft else { return }
        if let index = updated.prefs.diet.firstIndex(of: key.rawValue) {
            updated.prefs.diet.remove(at: index)
        } else {
            updated.prefs.diet.append(key.rawValue)
        }
        withAnimation(Motion.pop) { draft = updated }
    }

    private func syncDraft() {
        guard draft == nil, let member = live else { return }
        draft = member
        original = member
    }

    private func syncFromServer() {
        guard let member = live else { return }
        if draft == nil || !hasChanges {
            draft = member
            original = member
        }
    }

    private func back() {
        if canEdit && hasChanges {
            confirmLeave = true
        } else {
            dismiss()
        }
    }

    @discardableResult
    private func save() async -> Bool {
        guard canEdit, var updated = draft, let before = original else { return false }
        let newName = updated.displayName.trimmed
        updated.displayName = newName.isEmpty ? before.displayName : newName
        draft = updated
        guard updated != before else { return true }
        // Someone else may have edited the same person meanwhile: keep their tags too.
        updated.prefs = updated.prefs.merged(base: before.prefs, theirs: live?.prefs ?? before.prefs)
        var patch = MemberPatch()
        if updated.displayName != before.displayName { patch.displayName = updated.displayName }
        if updated.portion != before.portion { patch.portion = updated.portion }
        if updated.eatsByDefault != before.eatsByDefault { patch.eatsByDefault = updated.eatsByDefault }
        if updated.prefs != before.prefs { patch.prefs = updated.prefs }
        if updated.role != before.role { patch.role = updated.role }
        saving = true
        let ok = await model.updateMember(memberID, patch)
        saving = false
        if ok {
            original = updated
            draft = updated
            Haptics.success()
            model.toast("Saglabāts")
        }
        return ok
    }
}

// MARK: - Tag editor

private struct MemberTagEditor: View {
    let title: String
    var titleColor: Color = Palette.ink
    let tags: [String]
    var kind: TagChip.Kind = .normal
    var tint: Color = Palette.surface
    let editable: Bool
    let onAdd: (String) -> Void
    let onRemove: (String) -> Void

    // Not `private`: keeps the synthesized memberwise init usable from MemberView.
    @State var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(title)
                .font(.vBody)
                .foregroundStyle(titleColor)
                .accessibilityAddTraits(.isHeader)
            FlowLayout(spacing: Space.xs) {
                ForEach(tags, id: \.self) { tag in
                    if editable {
                        TagChip(title: tag, kind: kind, tint: tint) { onRemove(tag) }
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    } else {
                        MemberStaticTag(title: tag, kind: kind, tint: tint)
                    }
                }
                if editable {
                    AddTagChip(text: $text) { onAdd(text) }
                } else if tags.isEmpty {
                    Text("—").font(.vSub).foregroundStyle(Palette.label3)
                }
            }
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Read-only tag (no × button) for non-admins viewing someone else.
private struct MemberStaticTag: View {
    let title: String
    let kind: TagChip.Kind
    let tint: Color

    var body: some View {
        HStack(spacing: 6) {
            if kind == .allergy {
                Image(systemName: "exclamationmark.triangle.fill").font(.caption)
            }
            Text(title)
        }
        .font(.vSub)
        .foregroundStyle(kind == .allergy ? Palette.dangerText : Palette.ink)
        .padding(.horizontal, 14)
        .frame(minHeight: Size.chip)
        .background(kind == .allergy ? Palette.tomatoSoft : tint, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
        .background(Capsule().fill(Palette.ink).offset(y: 3))
    }
}
