//  Chips.swift — selectable chips, removable tag chips, scrolling chip rows
//  with an edge fade, and a wrapping flow layout.

import SwiftUI

/// Single/multi-select chip (mood, diet, filters). Selected = accent fill.
struct Chip: View {
    let title: String
    var systemImage: String? = nil
    var isSelected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage).font(.footnote.weight(.semibold)) }
                Text(title)
            }
            .font(.vSub)
            .padding(.horizontal, 15)
            .frame(minHeight: Size.chip)
            .foregroundStyle(Palette.ink)
            .background(isSelected ? Palette.accent : Palette.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
            .background(Capsule().fill(Palette.ink).offset(y: 3))
            .contentShape(Capsule())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 3))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: isSelected)
    }
}

/// Removable tag (likes, dislikes, never-eat, wishes, staples).
/// `.allergy` uses danger tint + warning symbol so it is never confused with "Negaršo".
struct TagChip: View {
    enum Kind { case normal, allergy }
    let title: String
    var kind: Kind = .normal
    var tint: Color? = nil          // e.g. Palette.mintSoft for "Garšo", lemonSoft for "Negaršo"
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            if kind == .allergy { Image(systemName: "exclamationmark.triangle.fill").font(.caption) }
            Text(title)
            Button(action: onRemove) {
                Image(systemName: "xmark").font(.caption.weight(.bold))
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Noņemt \(title)"))
        }
        .font(.vSub)
        .padding(.leading, 14).padding(.trailing, 8)
        .frame(minHeight: Size.chip)
        .foregroundStyle(kind == .allergy ? Palette.dangerText : Palette.ink)
        .background(kind == .allergy ? Palette.tomatoSoft : (tint ?? Palette.surface), in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
        .background(Capsule().fill(Palette.ink).offset(y: 3))
    }
}

/// Dashed "+ Pievienot" chip that turns into an inline TextField.
struct AddTagChip: View {
    @Binding var text: String
    var placeholder: String = "Pievienot"
    let onSubmit: () -> Void
    @State private var isEditing = false
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if isEditing {
                TextField(placeholder, text: $text)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { onSubmit(); text = "" }
                    .frame(width: 140)
            } else {
                Button { isEditing = true; focused = true } label: {
                    Label(placeholder, systemImage: "plus")
                }
                .buttonStyle(.plain)
            }
        }
        .font(.vSub)
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 14)
        .frame(minHeight: Size.chip)
        .background(Palette.fill, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
        .onChange(of: focused) { _, isFocused in if !isFocused { isEditing = false } }
    }
}

/// Horizontally scrolling chips with a trailing fade, so it is obvious the row scrolls.
struct ChipRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.xs) { content }
                .padding(.horizontal, Space.lg)
        }
        .mask(
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 36)
            }
        )
    }
}

/// Wrapping layout for chip groups (diet, mood, tags).
struct FlowLayout: Layout {
    var spacing: CGFloat = Space.xs

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].indices.isEmpty ? size.width : size.width + spacing
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            let isFirst = rows[rows.count - 1].indices.isEmpty
            rows[rows.count - 1].indices.append(index)
            rows[rows.count - 1].width += isFirst ? size.width : size.width + spacing
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}

#Preview("Chips") {
    VStack(alignment: .leading, spacing: 16) {
        ChipRow {
            Chip(title: "Visas", isSelected: true) {}
            Chip(title: "Saglabātās", systemImage: "heart") {}
            Chip(title: "Gatavotas") {}
            Chip(title: "Vista") {}
            Chip(title: "Gaļa") {}
        }
        FlowLayout {
            TagChip(title: "sēnes") {}
            TagChip(title: "zemesrieksti", kind: .allergy) {}
            AddTagChip(text: .constant("")) {}
        }
        .padding(.horizontal)
    }
    .virtuveAppearance()
}
