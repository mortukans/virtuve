//  States.swift — empty, error and loading patterns, toast with undo.
//  Rule: every list/detail screen has three states besides content:
//  loading (skeleton or ProgressView), empty (ContentUnavailableView + 1 action),
//  error (ErrorState + retry). No more "failures look empty".

import SwiftUI

/// Empty state = system ContentUnavailableView, styled.
struct EmptyState<Actions: View>: View {
    let title: String
    let systemImage: String
    let message: String
    var color: Color = Palette.accent        // the tab's colour
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 40, weight: .bold))
                .frame(width: 88, height: 88)
                .sticker(color, radius: 28, shadow: 4)
                .rotationEffect(.degrees(-6))
                .bob()
                .padding(.bottom, 10)
            Text(title).font(.vTitle).multilineTextAlignment(.center).riseIn(1)
            Text(message).font(.vSub).foregroundStyle(Palette.label2).multilineTextAlignment(.center).riseIn(2)
            VStack(spacing: Space.sm) { actions }.frame(maxWidth: 320).padding(.top, 14).riseIn(3)
        }
        .padding(.horizontal, 36)
        .accessibilityElement(children: .contain)
    }
}

/// Inline load error with retry (screen 11a).
struct ErrorState: View {
    var title: String = "Ups! Nav savienojuma"
    var message: String = "Pārbaudi interneta savienojumu un mēģini vēlreiz."
    var isRetrying = false
    let retry: () -> Void

    var body: some View {
        EmptyState(title: title, systemImage: "wifi.exclamationmark", message: message, color: Palette.lemon) {
            Button(action: retry) {
                VButtonLabel(title: "Mēģināt vēlreiz", systemImage: "arrow.clockwise", isLoading: isRetrying)
            }
            .buttonStyle(.vSecondary)
        }
    }
}

/// Grey placeholder card while AI works (Ko ēdam? → generating).
struct SkeletonCard: View {
    var imageHeight: CGFloat = 150
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle().fill(Palette.fill).frame(height: imageHeight).overlay(alignment: .bottom) { Rectangle().fill(Palette.ink).frame(height: 2) }
            RoundedRectangle(cornerRadius: 6).fill(Palette.fillStrong).frame(width: 220, height: 16).padding(.horizontal, 14)
            RoundedRectangle(cornerRadius: 6).fill(Palette.fill).frame(width: 140, height: 12).padding(.horizontal, 14).padding(.bottom, 14)
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .sticker()
        .redacted(reason: .placeholder)
        .accessibilityHidden(true)
    }
}

/// Placeholder rows in the shape of the real list rows (settings, members, plan days) so a
/// loading list never reads as an empty page. Pulses gently; hidden from VoiceOver.
struct SkeletonRows: View {
    var count: Int = 4
    var rowHeight: CGFloat = 64
    var showsAvatar = true
    @State private var dim = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        VStack(spacing: Space.sm) {
            ForEach(0..<count, id: \.self) { i in
                HStack(spacing: 12) {
                    if showsAvatar {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.fillStrong).frame(width: 40, height: 40)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 5).fill(Palette.fillStrong).frame(width: [170, 130, 150, 110][i % 4], height: 13)
                        RoundedRectangle(cornerRadius: 5).fill(Palette.fill).frame(width: [110, 90, 120, 70][i % 4], height: 10)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .frame(height: rowHeight)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).stroke(Palette.fill, lineWidth: 2))
            }
        }
        .opacity(dim ? 0.55 : 1)
        // Pulse is decoration: off with Reduce Motion (D-02).
        .onAppear { if !reduce { withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true } } }
        .accessibilityHidden(true)
    }
}

/// Short confirmation after an action, with optional undo (screen 11b).
/// Show for 4 s above the bottom bar; announce to VoiceOver.
struct Toast: View {
    let message: String
    var undo: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "checkmark").font(.headline.weight(.black)).foregroundStyle(.white)
                .frame(width: 40, height: 40).sticker(Palette.mint, radius: 13, shadow: 0).rotationEffect(.degrees(-8)).popIn(delay: 0.15)
            Text(message).font(.vBody).frame(maxWidth: .infinity, alignment: .leading)
            if let undo {
                Button("Atsaukt", action: undo).font(.vBody).foregroundStyle(Palette.freshText)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .sticker(Palette.mintSoft)
        .padding(.horizontal, Space.md)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityAddTraits(.isStaticText)
    }
}

/// Section header used on Home (title3 bold + optional trailing link).
struct SectionHeader: View {
    let title: String
    var linkTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.vSection)
            Spacer()
            if let linkTitle, let action {
                Button(linkTitle, action: action).font(.vSub).foregroundStyle(Palette.ink).underline()
            }
        }
        .padding(.horizontal, Space.lg)
        .padding(.top, 26).padding(.bottom, 10)
        .accessibilityAddTraits(.isHeader)
    }
}
