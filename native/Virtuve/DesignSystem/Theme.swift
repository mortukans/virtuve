//  Theme.swift — Virtuve 2.0 "Spēle" design tokens
//  Source of truth: tokens/tokens.json. Colours live in Assets.xcassets (Colors/*).
//  Target: iOS 17+. LIGHT appearance only: `.preferredColorScheme(.light)` on the root.
//
//  The look: warm cream background, white "sticker" cards with a 2 pt ink outline and a
//  hard (blur 0) ink shadow offset downward, chunky pressable buttons, rounded type,
//  one colour per tab. Semantic names from V1 (accent, fresh, danger…) are kept, so the
//  screen specs stay valid.
//
//  Xcode 15+ also generates `Color.accent`-style symbols from the asset catalogue. To avoid
//  clashes we expose tokens under `Palette`, `Space`, `Radius`, `Size`.

import SwiftUI

// MARK: - Colour

enum Palette {
    // Surfaces
    static let bg          = Color("bg")          // #FFF6E6 cream
    static let surface     = Color("surface")     // #FFFFFF cards
    static let fill        = Color("fill")        // #F4EADB segmented track
    static let fillStrong  = Color("fillStrong")  // #EFE4D2
    static let separator   = Color("separator")   // #EFE4D2 dashed dividers

    // Ink & text
    static let ink     = Color("ink")      // #231B12 outlines, hard shadows, text
    static let label   = Color("label")    // = ink
    static let label2  = Color("label2")   // #6B6157
    static let label3  = Color("label3")   // #7A7066

    // Action
    static let accent   = Color("accent")    // #FFB43E saffron — ONE primary action per screen
    static let onAccent = Color("onAccent")  // ink

    // Game palette (also tab colours)
    static let tomato = Color("tomato")  // Receptes · "Nē" · destructive
    static let mint   = Color("mint")    // Virtuve · "Gribu" · success
    static let sky    = Color("sky")     // Pirkumi · live
    static let grape  = Color("grape")   // Mēs · Garšas tests
    static let lemon  = Color("lemon")   // "Der" · timers · rewards
    static let pink   = Color("pink")    // Švīko · saved

    // Soft tints for card backgrounds
    static let saffronSoft = Color("saffronSoft"), tomatoSoft = Color("tomatoSoft"), mintSoft = Color("mintSoft")
    static let skySoft = Color("skySoft"), grapeSoft = Color("grapeSoft"), lemonSoft = Color("lemonSoft"), pinkSoft = Color("pinkSoft")

    // Status (semantic, kept from V1)
    static let fresh  = Color("fresh")   // = mint
    static let soon   = Color("soon")    // = lemon
    static let today  = Color("today")   // #FF8A3D
    static let danger = Color("danger")  // = tomato
    static let info   = Color("info")    // = sky
    static let saved  = Color("saved")   // = pink

    // Status TEXT on light backgrounds (the fills above are too light for small text)
    static let freshText  = Color("freshText")   // #1E9E6A
    static let soonText   = Color("soonText")    // #9A6A00
    static let dangerText = Color("dangerText")  // #D2382A

    static let accentSoft = saffronSoft
    static let infoSoft = skySoft
    static let dangerSoft = tomatoSoft

    /// Member identity colours, assigned in join order (index % 5).
    static let members: [Color] = [Color("member1"), Color("member2"), Color("member3"), Color("member4"), Color("member5")]

    /// Tab colours (active tab icon tile).
    static func tab(_ tab: AppTab) -> Color {
        switch tab {
        case .tonight: accent
        case .recipes: tomato
        case .kitchen: mint
        case .shopping: sky
        case .household: grape
        }
    }
}

// MARK: - Spacing, radius, sizes

enum Space {
    static let xxs: CGFloat = 4, xs: CGFloat = 8, sm: CGFloat = 12, md: CGFloat = 16
    static let lg: CGFloat = 20, xl: CGFloat = 24, xxl: CGFloat = 32
}

enum Radius {
    static let tag: CGFloat = 13
    static let compactButton: CGFloat = 15
    static let field: CGFloat = 16
    static let button: CGFloat = 18
    static let group: CGFloat = 20
    static let card: CGFloat = 22
    static let sheet: CGFloat = 28
}

enum Size {
    static let button: CGFloat = 56
    static let compactButton: CGFloat = 46
    static let chip: CGFloat = 38
    static let field: CGFloat = 54
    static let rowMin: CGFloat = 56
    static let roundButton: CGFloat = 44
    static let minTouch: CGFloat = 44
    static let outline: CGFloat = 2
}

// MARK: - Type (SF Pro Rounded, Dynamic Type styles)

extension Font {
    static let vLargeTitle = Font.system(.largeTitle, design: .rounded).weight(.bold)   // 34
    static let vTitle      = Font.system(.title, design: .rounded).weight(.bold)        // 28
    static let vCardTitle  = Font.system(.title2, design: .rounded).weight(.semibold)   // 22
    static let vSection    = Font.system(.title3, design: .rounded).weight(.semibold)   // 20
    static let vButton     = Font.system(.title3, design: .rounded).weight(.semibold)   // 19
    static let vBody       = Font.system(.body, design: .rounded).weight(.heavy)        // 17
    static let vSub        = Font.system(.subheadline, design: .rounded).weight(.heavy) // 15
    static let vCaption    = Font.system(.footnote, design: .rounded).weight(.black)    // 13
    static let vStep       = Font.system(.title, design: .rounded).weight(.semibold)    // 26–28 cook step
    static let vTimer      = Font.system(size: 44, weight: .bold, design: .rounded).monospacedDigit()
}

// MARK: - The "sticker" look

struct StickerModifier: ViewModifier {
    var fill: Color = Palette.surface
    var radius: CGFloat = Radius.card
    var shadow: CGFloat = 4

    func body(content: Content) -> some View {
        content
            .background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
            .background(   // hard shadow: an ink copy of the shape, offset down, no blur
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Palette.ink).offset(y: shadow)
            )
    }
}

extension View {
    /// White card with ink outline and hard shadow. Use for every card, group and tile.
    func sticker(_ fill: Color = Palette.surface, radius: CGFloat = Radius.card, shadow: CGFloat = 4) -> some View {
        modifier(StickerModifier(fill: fill, radius: radius, shadow: shadow))
    }

    /// Apply once on the root view.
    func virtuveAppearance() -> some View {
        self
            .preferredColorScheme(.light)
            .tint(Palette.ink)
            .fontDesign(.rounded)
            .foregroundStyle(Palette.ink)
            .background(Palette.bg.ignoresSafeArea())
    }

    /// Lists/Forms: we don't use the system inset-grouped style in V2. Build groups as
    /// `VStack` inside `.sticker()` with dashed dividers (see `StickerGroup`).
    func virtuveListStyle() -> some View {
        self.scrollContentBackground(.hidden).background(Palette.bg)
    }
}

/// A list group in the sticker style. Put `DashedDivider()` between rows yourself:
///   StickerGroup { RowA(); DashedDivider(); RowB() }
struct StickerGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .sticker(radius: Radius.group)
            .padding(.horizontal, Space.md)
    }
}

struct DashedDivider: View {
    var body: some View {
        Line().stroke(Palette.separator, style: StrokeStyle(lineWidth: 2, dash: [6, 5])).frame(height: 2)
    }
    private struct Line: Shape {
        func path(in rect: CGRect) -> Path { Path { $0.move(to: CGPoint(x: 0, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) } }
    }
}
