//  Recipes.swift — recipe card (AI results), recipe grid tile (library),
//  "have X of Y" line, vote option card.

import SwiftUI

/// "✓ Ir 7 no 8 · Jāpērk: krējums"
struct HaveLine: View {
    let have: Int
    let total: Int
    var toBuy: [String] = []

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.mint)
            Text("Ir \(have) no \(total)").foregroundStyle(Palette.label2)
            if !toBuy.isEmpty {
                Text("·").foregroundStyle(Palette.label3)
                Text(buyText).foregroundStyle(Palette.soonText).lineLimit(1)
            }
        }
        .font(.footnote)
    }

    private var buyText: String {
        toBuy.count <= 1 ? "Jāpērk: \(toBuy.first ?? "")" : "Jāpērk: \(toBuy[0]) +\(toBuy.count - 1)"
    }
}

/// Large card used for AI results (Ko ēdam? → 3 idejas). Whole card taps to detail.
/// Only one action on the card itself: the heart. Cook / add-missing live in detail.
struct RecipeCard: View {
    let title: String
    let imageURL: URL?
    let minutes: Int
    let servings: Int
    let have: Int
    let total: Int
    var toBuy: [String] = []
    var isAIImage = false
    @Binding var isSaved: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                RecipeImage(url: imageURL, title: title)
                    .frame(height: 168)
                    .clipped()
                HeartButton(isSaved: $isSaved).padding(10)
            }
            .overlay(alignment: .topLeading) {
                if isAIImage && imageURL != nil {
                    Label("AI priekšskatījums", systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8).frame(height: 24)
                        .background(.black.opacity(0.6), in: Capsule())
                        .padding(10)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Label("\(minutes) min · \(servings) porcijas", systemImage: "clock")
                    .font(.footnote).foregroundStyle(Palette.label2)
                HaveLine(have: have, total: total, toBuy: toBuy).padding(.top, 4)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .sticker()
        .accessibilityElement(children: .contain)
    }
}

/// Library grid tile (Receptes tab, 2 columns, 12 pt gutter, 18 pt row gap).
struct RecipeTile: View {
    let title: String
    let imageURL: URL?
    let minutes: Int
    let servings: Int
    var isSaved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            RecipeImage(url: imageURL, title: title)
                .aspectRatio(1 / 0.85, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
                .overlay(alignment: .topTrailing) {
                    if isSaved {
                        Image(systemName: "heart.fill").foregroundStyle(Palette.saved).padding(8)
                    }
                }
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(2).padding(.top, 6)
            Text("\(minutes) min · \(servings) porc.").font(.footnote).foregroundStyle(Palette.label3)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Photo, or a typographic fallback when a recipe has no photo yet.
struct RecipeImage: View {
    let url: URL?
    let title: String

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image): image.resizable().scaledToFill()
            default: fallback
            }
        }
        .accessibilityHidden(true)
    }

    /// No photo (AI ideas, imports): a calm food sticker instead of repeating the title.
    private var fallback: some View {
        ZStack {
            Palette.saffronSoft
            Image(systemName: "fork.knife")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(width: 76, height: 76)
                .sticker(Palette.accent, radius: 24, shadow: 3)
                .rotationEffect(.degrees(-6))
        }
    }
}

struct HeartButton: View {
    @Binding var isSaved: Bool
    var body: some View {
        Button { isSaved.toggle() } label: {
            Image(systemName: isSaved ? "heart.fill" : "heart")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(isSaved ? Palette.tomato : Palette.ink)
                .frame(width: 36, height: 36)
                .background(Palette.surface, in: Circle())
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
                .frame(width: Size.minTouch, height: Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: isSaved)
        .accessibilityLabel(isSaved ? Text("Noņemt no saglabātajām") : Text("Saglabāt recepti"))
    }
}

// MARK: - Vote

enum VoteChoice: String, CaseIterable, Codable, Hashable { case want, ok, no
    var title: String { switch self { case .want: "Gribu!"; case .ok: "Der"; case .no: "Nē" } }
    var color: Color { switch self { case .want: Palette.mint; case .ok: Palette.lemon; case .no: Palette.tomato } }
}

struct VoteOptionCard: View {
    let title: String
    let meta: String                    // "25 min · 4 porcijas · Ir 7 no 8"
    @Binding var myVote: VoteChoice?
    let voters: [(initial: String, color: Color, choice: VoteChoice)]
    var isLeader = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()

            }
            Text(meta).font(.footnote).foregroundStyle(Palette.label3).padding(.top, -6)
            HStack(spacing: 6) {
                ForEach(VoteChoice.allCases, id: \.self) { choice in
                    let on = myVote == choice
                    Button { myVote = choice } label: {
                        Text(choice.title).font(.vSub)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(Palette.ink)
                            .background(on ? choice.color : Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.ink).offset(y: on ? 0 : 3))
                            .offset(y: on ? 3 : 0)          // a chosen vote stays "pressed in"
                    }
                    .buttonStyle(.plain)
                    .animation(Motion.pop, value: on)
                    .sensoryFeedback(.selection, trigger: on)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            HStack(spacing: 12) {
                ForEach(Array(voters.enumerated()), id: \.offset) { _, v in
                    HStack(spacing: 4) {
                        MemberAvatar(initial: v.initial, color: v.color, size: 22)
                        Text(v.choice.title).font(.footnote).foregroundStyle(Palette.label2)
                    }
                }
            }
        }
        .padding(12)
        .sticker(isLeader ? Color(red: 1, green: 0.984, blue: 0.937) : Palette.surface)
        .overlay(alignment: .topTrailing) {
            if isLeader {   // "Līderis" trophy tag pops in when the leader changes
                Label("Līderis", systemImage: "trophy.fill").font(.vCaption)
                    .padding(.horizontal, 10).frame(height: 26)
                    .background(Palette.lemon, in: Capsule()).overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 2))
                    .offset(x: -14, y: -13).transition(.scale.combined(with: .opacity))
            }
        }
        .animation(Motion.pop, value: isLeader)
    }
}
