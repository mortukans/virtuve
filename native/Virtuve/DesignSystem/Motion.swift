//  Motion.swift — Virtuve 2.0 animation kit ("game feel").
//  Every value here matches 04-Motion.md and the live demos on the canvas
//  (Dizaina sistēma un kustības board). All effects respect Reduce Motion.
//  iOS 17+ (PhaseAnimator, KeyframeAnimator, sensoryFeedback).

import SwiftUI

// MARK: - Springs

enum Motion {
    /// Default UI spring (sheets, toggles, layout changes).
    static let standard = Animation.spring(response: 0.35, dampingFraction: 0.85)
    /// Bouncy entrance ("rise"): cards, rows, buttons appearing.
    static let rise = Animation.spring(response: 0.45, dampingFraction: 0.62)
    /// Overshooting pop: badges, stickers, stars, checkmarks.
    static let pop = Animation.spring(response: 0.35, dampingFraction: 0.5)
    /// Card dealing (idea cards, swipe deck, result reveal).
    static let deal = Animation.spring(response: 0.5, dampingFraction: 0.7)
    /// Progress bars and counters.
    static let fill = Animation.spring(response: 0.6, dampingFraction: 0.7)
    /// Delay between items in a staggered entrance.
    static let stagger: Double = 0.06
}

// MARK: - Entrances
//
// Entrances start together with the push / cover transition: the movement keeps its
// stagger, but opacity fades in fast with a capped delay, so a screen never sits as an
// empty cream page while its content waits for its turn (fix list #12).

private enum Entrance {
    /// Longest an entering view may stay fully transparent.
    static let maxFadeDelay: Double = 0.08
    static let fadeCurve = Animation.easeOut(duration: 0.18)
    static func fade(after delay: Double) -> Animation { fadeCurve.delay(min(max(delay, 0), maxFadeDelay)) }
}

private struct RiseIn: ViewModifier {
    let index: Int
    @State private var shown = false
    @State private var visible = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .offset(y: shown || reduce ? 0 : 22)
            .scaleEffect(shown || reduce ? 1 : 0.96)
            .onAppear {
                let delay = Double(index) * Motion.stagger
                if reduce {
                    withAnimation(.easeOut(duration: 0.2)) { shown = true; visible = true }
                } else {
                    withAnimation(Entrance.fade(after: delay * 0.5)) { visible = true }
                    withAnimation(Motion.rise.delay(delay)) { shown = true }
                }
            }
    }
}

private struct PopIn: ViewModifier {
    let delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown || reduce ? 1 : 0.2)
            .opacity(shown ? 1 : 0)
            .onAppear { withAnimation(reduce ? .easeOut(duration: 0.2) : Motion.pop.delay(delay)) { shown = true } }
    }
}

private struct DealIn: ViewModifier {
    let index: Int
    @State private var shown = false
    @State private var visible = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    func body(content: Content) -> some View {
        content
            .offset(x: shown || reduce ? 0 : 40, y: shown || reduce ? 0 : 160)
            .rotationEffect(.degrees(shown || reduce ? 0 : 14))
            .scaleEffect(shown || reduce ? 1 : 0.85)
            .opacity(visible ? 1 : 0)
            .onAppear {
                let delay = Double(index) * 0.1
                if reduce {
                    withAnimation(.easeOut(duration: 0.2)) { shown = true; visible = true }
                } else {
                    withAnimation(Entrance.fade(after: delay)) { visible = true }
                    withAnimation(Motion.deal.delay(delay)) { shown = true }
                }
            }
    }
}

extension View {
    /// Staggered bouncy entrance. Give list items their index (0, 1, 2…); cap at ~10.
    func riseIn(_ index: Int = 0) -> some View { modifier(RiseIn(index: min(index, 10))) }
    /// Overshooting scale-in for stickers, badges, stars.
    func popIn(delay: Double = 0) -> some View { modifier(PopIn(delay: delay)) }
    /// Card flies in from the bottom-right like it's being dealt.
    func dealIn(_ index: Int = 0) -> some View { modifier(DealIn(index: index)) }
}

// MARK: - Ambient loops (use sparingly: max 2 looping things on screen)

extension View {
    /// Little shake every 2.6 s — ONLY for food that must be used soon, and live/attention stickers.
    func wiggle(isActive: Bool = true) -> some View {
        modifier(WiggleLoop(isActive: isActive))
    }
    /// Soft ring pulse — "today" node, live vote "Balsot" button.
    func pulseRing(color: Color = Palette.accent, isActive: Bool = true) -> some View {
        modifier(PulseRing(color: color, isActive: isActive))
    }
    /// Gentle float (±7 pt, 2.8 s) — empty-state stickers, hourglass, mascot-like icons.
    func bob(isActive: Bool = true) -> some View { modifier(Bob(isActive: isActive)) }
    /// Primary CTA "breathing" (1.0 ↔ 1.035, 2.4 s) — only the main button of a celebratory/start screen.
    func breathe(isActive: Bool = true) -> some View { modifier(Breathe(isActive: isActive)) }
}

private struct WiggleLoop: ViewModifier {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View {
        if reduce || !isActive { content } else {
            content.keyframeAnimator(initialValue: 0.0, repeating: true) { view, angle in
                view.rotationEffect(.degrees(angle))
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(0, duration: 1.9)
                    CubicKeyframe(-9, duration: 0.1); CubicKeyframe(8, duration: 0.15)
                    CubicKeyframe(-5, duration: 0.15); CubicKeyframe(3, duration: 0.15); CubicKeyframe(0, duration: 0.15)
                }
            }
        }
    }
}

private struct PulseRing: ViewModifier {
    let color: Color, isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View {
        content.background {
            if isActive && !reduce {
                PhaseAnimator([false, true]) { on in
                    Circle().stroke(color.opacity(on ? 0 : 0.55), lineWidth: on ? 12 : 0)
                        .scaleEffect(on ? 1.35 : 1)
                } animation: { on in on ? .easeOut(duration: 1.8) : .linear(duration: 0) }
            }
        }
    }
}

private struct Bob: ViewModifier {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View {
        if reduce || !isActive { content } else {
            content.phaseAnimator([0.0, -7.0]) { v, y in v.offset(y: y) } animation: { _ in .easeInOut(duration: 1.4) }
        }
    }
}

private struct Breathe: ViewModifier {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View {
        if reduce || !isActive { content } else {
            content.phaseAnimator([1.0, 1.035]) { v, s in v.scaleEffect(s) } animation: { _ in .easeInOut(duration: 1.2) }
        }
    }
}

// MARK: - Pressable "chunky" buttons

/// Every tappable sticker (buttons, chips, tiles) sinks into its shadow when pressed.
struct ChunkyPressStyle: ButtonStyle {
    var shadow: CGFloat = 5
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(y: configuration.isPressed ? shadow - 1 : 0)
            .animation(.spring(response: 0.18, dampingFraction: 0.7), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { _, pressed in pressed }
    }
}

// MARK: - Celebration

/// Confetti burst for: vote match (03b), cook finished with "Super" (05d), quiz result (13d),
/// shopping list completed (08a), onboarding finished (00d → 01). Pair with `.sensoryFeedback(.success)`.
struct ConfettiView: View {
    var count = 40
    var duration: Double = 2.6
    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let colors: [Color] = [Palette.accent, Palette.tomato, Palette.mint, Palette.sky, Palette.grape, Palette.lemon, Palette.pink]

    var body: some View {
        if reduce { EmptyView() } else {
            TimelineView(.animation) { timeline in
                Canvas { ctx, size in
                    let t = timeline.date.timeIntervalSince(start)
                    guard t < duration + 1 else { return }
                    for i in 0..<count {
                        var rng = SeededRandom(seed: UInt64(i + 1))
                        let x = rng.next() * size.width
                        let speed = 380 + rng.next() * 320
                        let delay = rng.next() * 0.6
                        let local = max(0, t - delay)
                        let y = -30 + local * speed
                        let angle = Angle.degrees(local * (200 + rng.next() * 400))
                        let rect = CGRect(x: -5, y: -8, width: 10, height: 16)
                        var c = ctx
                        c.translateBy(x: x + sin(local * 4 + Double(i)) * 18, y: y)
                        c.rotate(by: angle)
                        c.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(colors[i % colors.count]))
                        c.stroke(Path(roundedRect: rect, cornerRadius: 3), with: .color(Palette.ink), lineWidth: 2)
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

private struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 6364136223846793005 &+ 1442695040888963407 }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}

// MARK: - Numbers

extension View {
    /// Counters ("3/9", "8 jautājumi", "5 no 7") roll instead of jumping.
    func rollingNumber() -> some View { contentTransition(.numericText()) }
}

#Preview("Motion kit") {
    struct Demo: View {
        @State private var party = 0
        var body: some View {
            ZStack {
                VStack(spacing: 16) {
                    ForEach(0..<3) { i in
                        Text("Kartīte \(i + 1)").font(.vCardTitle).frame(maxWidth: .infinity, minHeight: 70)
                            .sticker().riseIn(i)
                    }
                    Image(systemName: "star.fill").font(.largeTitle).foregroundStyle(Palette.lemon).popIn(delay: 0.3).wiggle()
                    Button("Sakrita!") { party += 1 }
                        .font(.vButton).frame(maxWidth: .infinity, minHeight: Size.button)
                        .sticker(Palette.accent, radius: Radius.button, shadow: 5)
                        .buttonStyle(ChunkyPressStyle())
                        .sensoryFeedback(.success, trigger: party)
                }
                .padding()
                if party > 0 { ConfettiView().id(party) }
            }
            .virtuveAppearance()
        }
    }
    return Demo()
}
