//  Buttons.swift — chunky sticker buttons, round buttons, bottom action bar.

import SwiftUI

/// Full-width chunky button: coloured fill, 2 pt ink outline, 5 pt hard shadow.
/// Pressing sinks it into its shadow. `.primary` = saffron (one per screen).
struct VButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, destructive, colored(Color) }
    var kind: Kind = .primary
    var height: CGFloat = Size.button

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let compact = height < Size.button
        let shadow: CGFloat = compact ? 4 : 5
        let pressed = configuration.isPressed
        return configuration.label
            .font(compact ? .system(.headline, design: .rounded).weight(.semibold) : .vButton)
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(fill, in: RoundedRectangle(cornerRadius: compact ? Radius.compactButton : Radius.button, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: compact ? Radius.compactButton : Radius.button, style: .continuous)
                .strokeBorder(Palette.ink, lineWidth: Size.outline))
            .background(RoundedRectangle(cornerRadius: compact ? Radius.compactButton : Radius.button, style: .continuous)
                .fill(Palette.ink).offset(y: pressed ? 1 : shadow))
            .offset(y: pressed ? shadow - 1 : 0)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(.spring(response: 0.18, dampingFraction: 0.7), value: pressed)
            .sensoryFeedback(.impact(weight: .light), trigger: pressed) { _, now in now }
    }

    private var fill: Color {
        switch kind {
        case .primary: Palette.accent
        case .secondary: Palette.surface
        case .destructive: Palette.tomato
        case .colored(let c): c
        }
    }
    private var foreground: Color {
        switch kind {
        case .destructive: .white
        default: Palette.ink
        }
    }
}

extension ButtonStyle where Self == VButtonStyle {
    static var vPrimary: VButtonStyle { VButtonStyle(kind: .primary) }
    static var vSecondary: VButtonStyle { VButtonStyle(kind: .secondary) }
    static var vDestructive: VButtonStyle { VButtonStyle(kind: .destructive) }
    static var vCompact: VButtonStyle { VButtonStyle(kind: .secondary, height: Size.compactButton) }
    static func vColored(_ c: Color, compact: Bool = false) -> VButtonStyle { VButtonStyle(kind: .colored(c), height: compact ? Size.compactButton : Size.button) }
}

/// Button label with optional SF Symbol and its own loading state.
struct VButtonLabel: View {
    let title: String
    var systemImage: String? = nil
    var isLoading = false

    var body: some View {
        HStack(spacing: 10) {
            if isLoading {
                ProgressView().tint(Palette.ink)
            } else if let systemImage {
                Image(systemName: systemImage).fontWeight(.bold)
            }
            Text(title)
        }
        .contentShape(Rectangle())
    }
}

/// Round chunky button (toolbar back/close/⋯, +, ♥, game buttons). 44 pt default.
struct RoundButton: View {
    let systemImage: String
    let accessibilityLabel: String
    var fill: Color = Palette.surface
    var iconColor: Color = Palette.ink
    var size: CGFloat = Size.roundButton
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.4, weight: .bold, design: .rounded))
                .foregroundStyle(iconColor)
                .frame(width: size, height: size)
                .background(fill, in: Circle())
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
                .background(Circle().fill(Palette.ink).offset(y: 3))
                .frame(minWidth: Size.minTouch, minHeight: Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 3))
        .accessibilityLabel(accessibilityLabel)
    }
}

/// Kept for V1 call sites.
typealias NavCircleButton = RoundButtonCompat
struct RoundButtonCompat: View {
    let systemImage: String
    let accessibilityLabel: String
    var onImage = false
    let action: () -> Void
    var body: some View { RoundButton(systemImage: systemImage, accessibilityLabel: accessibilityLabel, size: 42, action: action) }
}

/// Pinned actions at the bottom of a screen or sheet. No hairline in V2; the bar sits on bg.
/// Use with `.safeAreaInset(edge: .bottom) { BottomActionBar { … } }`.
struct BottomActionBar<Content: View>: View {
    var axis: Axis = .vertical
    var background: Color = Palette.bg
    @ViewBuilder var content: Content

    var body: some View {
        Group {
            if axis == .vertical {
                VStack(spacing: Space.sm) { content }
            } else {
                HStack(alignment: .bottom, spacing: Space.sm) { content }
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.sm)
        .padding(.bottom, Space.xs)
        .background(background)
    }
}

#Preview("Buttons") {
    VStack(spacing: 16) {
        Button {} label: { VButtonLabel(title: "Dalīt kārtis!", systemImage: "sparkles") }.buttonStyle(.vPrimary)
        Button {} label: { VButtonLabel(title: "Man ir ielūguma kods") }.buttonStyle(.vSecondary)
        Button {} label: { VButtonLabel(title: "Importēt", isLoading: true) }.buttonStyle(.vPrimary)
        Button {} label: { VButtonLabel(title: "Jā, dzēst visu", systemImage: "trash") }.buttonStyle(.vDestructive)
        HStack { RoundButton(systemImage: "xmark", accessibilityLabel: "Aizvērt") {}; RoundButton(systemImage: "plus", accessibilityLabel: "Pievienot", fill: Palette.accent) {} }
    }
    .padding()
    .virtuveAppearance()
}
