//  Shared.swift — app-level building blocks used by every area (written for the rebuild,
//  on top of the designer's components): toast host, no-household state, screen header,
//  sticker segmented control, stepper, text field, settings-style rows, sheet chrome.

import SwiftUI

// MARK: - Toast host (11b)

struct ToastHost: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduce
    var active: Bool
    var edge: VerticalEdge
    var inset: CGFloat

    func body(content: Content) -> some View {
        content.overlay(alignment: edge == .top ? .top : .bottom) {
            if active, let t = model.toastMessage {
                // 11b: slides in from its edge + riseIn, icon pops; after 4 s slides back out.
                ToastBanner(message: t) { model.toastMessage = nil }
                    .riseIn()
                    .padding(edge == .top ? .top : .bottom, inset)
                    .id(t.id)
                    .transition(reduce ? .opacity : .move(edge: edge == .top ? .top : .bottom).combined(with: .opacity))
                    .task(id: t.id) {
                        UIAccessibility.post(notification: .announcement, argument: t.text)
                        try? await Task.sleep(nanoseconds: 4_000_000_000)
                        if model.toastMessage?.id == t.id { withAnimation(Motion.standard) { model.toastMessage = nil } }
                    }
            }
        }
        .animation(Motion.standard, value: model.toastMessage?.id)
    }
}

extension View {
    /// Shows `model.toastMessage`. Apply once per presentation layer.
    /// Tab shell: bottom, above the tab bar / pushed screen's CTA. Sheets and covers own a bottom
    /// action bar (Saglabāt, Gatavot!…), so their toasts drop in from the top and never cover it.
    func toastHost(active: Bool = true, edge: VerticalEdge = .bottom, inset: CGFloat = 12) -> some View {
        modifier(ToastHost(active: active, edge: edge, inset: inset))
    }
}

struct ToastBanner: View {
    let message: ToastMessage
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: message.systemImage ?? (message.isError ? "exclamationmark.triangle.fill" : "checkmark"))
                .font(.headline.weight(.black)).foregroundStyle(message.isError ? Palette.ink : .white)
                .frame(width: 40, height: 40)
                .sticker(message.isError ? Palette.tomato : Palette.mint, radius: 13, shadow: 0)
                .rotationEffect(.degrees(-8)).popIn(delay: 0.1)
            Text(message.text).font(.vBody).frame(maxWidth: .infinity, alignment: .leading)
            if let title = message.actionTitle, let action = message.action {
                Button(title) { action(); dismiss() }
                    .font(.vBody).foregroundStyle(message.isError ? Palette.dangerText : Palette.freshText)
                    .accessibilityIdentifier("toast.action")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .sticker(message.isError ? Palette.tomatoSoft : Palette.mintSoft)
        .padding(.horizontal, Space.md)
        .gesture(DragGesture().onEnded { if abs($0.translation.height) > 20 { dismiss() } })
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("toast")
    }
}

// MARK: - No household (10g) — shown on every tab when the user has no household

struct NoHouseholdView: View {
    @Environment(AppRouter.self) private var router
    @Environment(AppModel.self) private var model
    @State private var retrying = false
    var color: Color = Palette.accent

    var body: some View {
        if model.householdLoadFailed {
            // Not "no home": the list could not be read. Offering to create one here made duplicates.
            ErrorState(isRetrying: retrying) {
                retrying = true
                Task { await model.loadHouseholds(); retrying = false }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.bg)
        } else {
            empty
        }
    }

    private var empty: some View {
        EmptyState(title: "Izveido savu virtuvi", systemImage: "house",
                   message: "Mājsaimniecība apvieno virtuvi, pirkumus un plānu visiem mājiniekiem.", color: color) {
            Button { router.present(.createHousehold) } label: { VButtonLabel(title: "Izveidot mājsaimniecību", systemImage: "plus") }
                .buttonStyle(.vPrimary)
                .accessibilityIdentifier("nohouse.create")
            Button { router.present(.joinHousehold(code: nil)) } label: { VButtonLabel(title: "Man ir ielūguma kods") }
                .buttonStyle(.vSecondary)
                .accessibilityIdentifier("nohouse.join")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.bg)
    }
}

// MARK: - Screen header (large title + subtitle + trailing buttons), used instead of nav titles

struct ScreenHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var subtitleDot: Color? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.vLargeTitle).lineLimit(2).minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    HStack(spacing: 6) {
                        if let subtitleDot { Circle().fill(subtitleDot).frame(width: 8, height: 8).overlay(Circle().stroke(Palette.ink, lineWidth: 1)) }
                        Text(subtitle).font(.vSub).foregroundStyle(Palette.label2)
                            .contentTransition(.numericText())   // counts in the subtitle roll (A-08)
                    }
                }
            }
            Spacer(minLength: 0)
            trailing
        }
        .padding(.horizontal, Space.lg)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.sm)
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, subtitleDot: Color? = nil) {
        self.init(title: title, subtitle: subtitle, subtitleDot: subtitleDot) { EmptyView() }
    }
}

// MARK: - Sticker segmented control

struct StickerSegmented<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let value = option.0, title = option.1
                let on = value == selection
                Button { withAnimation(Motion.standard) { selection = value } } label: {
                    Text(title).font(.vSub).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(Palette.ink)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.surface)
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.ink, lineWidth: 2))
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
                .sensoryFeedback(.selection, trigger: on) { _, now in now }
            }
        }
        .padding(4)
        .background(Palette.fill, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Palette.ink, lineWidth: 2))
    }
}

// MARK: - −/+ stepper with a rolling number

struct StickerStepper: View {
    @Binding var value: Int
    var range: ClosedRange<Int>
    var label: String? = nil

    var body: some View {
        HStack(spacing: Space.sm) {
            RoundButton(systemImage: "minus", accessibilityLabel: "Mazāk", size: 40) {
                if value > range.lowerBound { withAnimation(Motion.pop) { value -= 1 } }
            }
            .disabled(value <= range.lowerBound).opacity(value <= range.lowerBound ? 0.4 : 1)
            Text(label ?? "\(value)").font(.vCardTitle).monospacedDigit().rollingNumber()
                .frame(minWidth: 34)
            RoundButton(systemImage: "plus", accessibilityLabel: "Vairāk", size: 40) {
                if value < range.upperBound { withAnimation(Motion.pop) { value += 1 } }
            }
            .disabled(value >= range.upperBound).opacity(value >= range.upperBound ? 0.4 : 1)
        }
        .sensoryFeedback(.selection, trigger: value)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(Text("\(value)"))
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: if value < range.upperBound { value += 1 }
            case .decrement: if value > range.lowerBound { value -= 1 }
            @unknown default: break
            }
        }
    }
}

// MARK: - Text field in the sticker style (54 pt, accent stroke when focused)

struct StickerField: View {
    let placeholder: String
    @Binding var text: String
    var systemImage: String? = nil
    var label: String? = nil
    var submitLabel: SubmitLabel = .done
    var onSubmit: (() -> Void)? = nil
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let label { Text(label.uppercased()).font(.vCaption).foregroundStyle(Palette.label2).padding(.leading, 4) }
            HStack(spacing: 10) {
                if let systemImage { Image(systemName: systemImage).fontWeight(.bold).foregroundStyle(Palette.label2) }
                TextField(placeholder, text: $text)
                    .font(.vBody)
                    .focused($focused)
                    .submitLabel(submitLabel)
                    .onSubmit { onSubmit?() }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: Size.field)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                .strokeBorder(focused ? Palette.accent : Palette.ink, lineWidth: focused ? 3 : 2))
        }
    }
}

// MARK: - Section caption ("KAS ĒD") above sticker groups

struct GroupCaption: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.vCaption).foregroundStyle(Palette.label2).tracking(0.4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.lg + 4).padding(.top, Space.lg).padding(.bottom, Space.xs)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Settings-style row inside a StickerGroup: icon tile · title · value · chevron.
struct StickerRow: View {
    var systemImage: String? = nil
    var tint: Color = Palette.saffronSoft
    let title: String
    var subtitle: String? = nil
    var value: String? = nil
    var chevron = true
    var titleColor: Color = Palette.ink

    var body: some View {
        HStack(spacing: Space.sm) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 16, weight: .bold)).foregroundStyle(Palette.ink)
                    .frame(width: 36, height: 36).sticker(tint, radius: 11, shadow: 0)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.vBody).foregroundStyle(titleColor)
                if let subtitle { Text(subtitle).font(.vCaption).foregroundStyle(Palette.label2) }
            }
            Spacer(minLength: 4)
            if let value { Text(value).font(.vSub).foregroundStyle(Palette.label2).lineLimit(1) }
            if chevron { Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Palette.label3) }
        }
        .padding(.horizontal, Space.md)
        .frame(minHeight: Size.rowMin)
        .contentShape(Rectangle())
    }
}

/// Toggle row inside a StickerGroup (mint switch).
struct StickerToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.vBody)
                if let subtitle { Text(subtitle).font(.vCaption).foregroundStyle(Palette.label2) }
            }
        }
        .tint(Palette.mint)
        .padding(.horizontal, Space.md)
        .frame(minHeight: Size.rowMin)
        .sensoryFeedback(.selection, trigger: isOn)
    }
}

// MARK: - Sheet chrome

extension View {
    /// Standard sheet toolbar: leading "Atcelt"/close, inline title, optional trailing action.
    func sheetToolbar(_ title: String, cancelTitle: String = "Atcelt", onCancel: @escaping () -> Void,
                      trailingTitle: String? = nil, trailingDisabled: Bool = false, trailingLoading: Bool = false,
                      onTrailing: (() -> Void)? = nil) -> some View {
        self
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Palette.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(cancelTitle, action: onCancel).font(.vBody).foregroundStyle(Palette.ink)
                        .accessibilityIdentifier("sheet.cancel")
                }
                if let trailingTitle, let onTrailing {
                    ToolbarItem(placement: .confirmationAction) {
                        if trailingLoading { ProgressView() } else {
                            Button(trailingTitle, action: onTrailing).font(.vBody.weight(.black)).foregroundStyle(Palette.ink)
                                .disabled(trailingDisabled).opacity(trailingDisabled ? 0.4 : 1)
                                .accessibilityIdentifier("sheet.confirm")
                        }
                    }
                }
            }
    }

    /// Sticker look for nav bars on pushed screens (cream bar, ink back chevron).
    func virtuveNavBar() -> some View {
        self.toolbarBackground(Palette.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

// MARK: - Small helpers

/// Haptic one-shots outside of `.sensoryFeedback` (e.g. after async work).
enum Haptics {
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
    static func light() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
}

/// Horizontal shake for invalid input (wrong code, 4th priority).
struct Shake: GeometryEffect {
    var amount: CGFloat = 6
    var shakes: CGFloat = 3
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: amount * sin(animatableData * .pi * shakes * 2), y: 0))
    }
}

extension View {
    /// Increment `trigger` (withAnimation) to shake.
    func shake(_ trigger: Int) -> some View { modifier(Shake(animatableData: CGFloat(trigger))) }
}

// MARK: - Status bar shield

/// Paints the status-bar strip so content scrolling under a hidden nav bar doesn't collide
/// with the clock / Dynamic Island.
struct StatusBarShield: View {
    var color: Color = Palette.bg
    var body: some View {
        // A zero-height strip at the top of the safe area whose ShapeStyle background extends
        // up through the status-bar inset. (A GeometryReader that ignores the safe area reports
        // a top inset of 0, which left the strip empty and let titles slide under the clock.)
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 0)
            .background(color, ignoresSafeAreaEdges: .top)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
