//  OnboardingWelcomeStep.swift — 00a Sveiki.
//  Two food stickers deal in from both sides, the app mark pops in and bobs, title lines
//  rise in, light confetti drifts down every few seconds, "Sākam!" breathes.

import SwiftUI

struct OnboardingWelcomeStep: View {
    @Environment(AppModel.self) private var model
    let onStart: () -> Void
    let onJoin: () -> Void
    @State private var confettiRound = 0
    @State private var showConfetti = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: Space.lg)
            hero
            texts
                .padding(.top, Space.xxl + Space.xs)
            Spacer(minLength: Space.lg)
        }
        .padding(.horizontal, Space.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.bg.ignoresSafeArea())
        .overlay {
            if showConfetti {
                ConfettiView(count: 14, duration: 3.2)
                    .id(confettiRound)
                    .ignoresSafeArea()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { buttons }
        .task { await model.loadLibraryIfNeeded() }
        .task { await runConfetti() }
    }

    /// Light confetti: a few gentle bursts while the welcome is on screen. The view is removed
    /// between bursts so its animation timeline doesn't keep ticking.
    private func runConfetti() async {
        for burst in 0..<3 {
            if Task.isCancelled { return }
            confettiRound = burst
            showConfetti = true
            try? await Task.sleep(nanoseconds: 4_300_000_000)
            showConfetti = false
            if Task.isCancelled { return }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
        }
    }

    // MARK: hero

    private var photoURLs: [URL] {
        Array(model.library.compactMap { $0.imageURL }.prefix(2))
    }

    private var hero: some View {
        let urls = photoURLs
        return ZStack {
            OnboardingFoodSticker(url: urls.first, symbol: "fish.fill", tint: Palette.skySoft)
                .rotationEffect(.degrees(-9))
                .offset(x: -84, y: 12)
                .modifier(OnboardingSideDeal(fromLeft: true, delay: 0.05))
            OnboardingFoodSticker(url: urls.count > 1 ? urls[1] : nil, symbol: "carrot.fill", tint: Palette.mintSoft)
                .rotationEffect(.degrees(9))
                .offset(x: 84, y: 12)
                .modifier(OnboardingSideDeal(fromLeft: false, delay: 0.12))
            appMark
                .popIn(delay: 0.28)
                .bob()
        }
        .frame(height: 150)
        .accessibilityHidden(true)
    }

    private var appMark: some View {
        Image(systemName: "fork.knife")
            .font(.system(size: 50, weight: .bold))
            .foregroundStyle(Palette.onAccent)
            .frame(width: 112, height: 112)
            .sticker(Palette.accent, radius: 34, shadow: 6)
    }

    // MARK: texts

    private var texts: some View {
        VStack(spacing: Space.sm) {
            Text("Virtuve")
                .font(.system(size: 48, weight: .heavy, design: .rounded))
                .tracking(-1)
                .accessibilityAddTraits(.isHeader)
                .riseIn(6)
            Text("Vakariņas no tā,\nkas jau ir mājās!")
                .font(.vCardTitle.weight(.bold))
                .riseIn(7)
            Text("Mazāk domāšanas. Mazāk izmestas pārtikas. Mazāk strīdu par vakariņām.")
                .font(.vSub)
                .foregroundStyle(Palette.label2)
                .padding(.top, Space.xxs)
                .riseIn(8)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: buttons

    private var buttons: some View {
        BottomActionBar {
            Button(action: onStart) {
                VButtonLabel(title: "Sākam!", systemImage: "arrow.right")
            }
            .buttonStyle(.vPrimary)
            .breathe()
            .accessibilityIdentifier("onboarding.start")

            Button(action: onJoin) {
                VButtonLabel(title: "Man ir ielūguma kods")
            }
            .buttonStyle(.vSecondary)
            .accessibilityIdentifier("onboarding.join")
        }
    }
}

// MARK: - Food sticker (recipe photo, or a coloured food symbol until it loads)

struct OnboardingFoodSticker: View {
    let url: URL?
    let symbol: String
    let tint: Color

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            default:
                ZStack {
                    tint
                    Image(systemName: symbol)
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(Palette.ink)
                }
            }
        }
        .frame(width: 112, height: 122)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .sticker(Palette.surface, radius: 28, shadow: 4)
        .accessibilityHidden(true)
    }
}

// MARK: - Deal in from the left or right edge

private struct OnboardingSideDeal: ViewModifier {
    let fromLeft: Bool
    let delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    func body(content: Content) -> some View {
        let settled = shown || reduce
        let dx: CGFloat = fromLeft ? -220 : 220
        let angle: Double = fromLeft ? -24 : 24
        return content
            .offset(x: settled ? 0 : dx, y: settled ? 0 : 70)
            .rotationEffect(.degrees(settled ? 0 : angle))
            .scaleEffect(settled ? 1 : 0.85)
            .opacity(shown ? 1 : 0)
            .onAppear {
                let anim: Animation = reduce ? .easeOut(duration: 0.2) : Motion.deal.delay(delay)
                withAnimation(anim) { shown = true }
            }
    }
}
