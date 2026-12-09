//  GameTabBar.swift — the floating chunky tab bar (V2).
//  White sticker bar, 10 pt from the screen edges, 70 pt tall. The active tab's icon sits in
//  a tile of that tab's colour and pops when selected. Hidden in cook mode and sheets.

import SwiftUI

struct GameTabBar: View {
    @Binding var selection: AppTab
    var badges: [AppTab: Int] = [:]
    private let tabs: [AppTab] = [.tonight, .recipes, .kitchen, .shopping, .household]
    /// Bar (70) + its bottom padding (4), above the home-indicator safe area.
    static let height: CGFloat = 74

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { tab in
                let on = tab == selection
                Button { withAnimation(Motion.pop) { selection = tab } } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tab.symbol)   // the coloured tile marks the active tab
                            .font(.system(size: 18, weight: .bold))
                            .frame(width: 48, height: 34)
                            .background {
                                if on {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.tab(tab))
                                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.ink, lineWidth: 2))
                                        .transition(.scale(scale: 0.5).combined(with: .opacity))
                                }
                            }
                            .overlay(alignment: .topTrailing) {
                                if let n = badges[tab], n > 0 {
                                    Text("\(n)").font(.system(size: 11, weight: .black, design: .rounded)).foregroundStyle(.white)
                                        .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 20)
                                        .background(Palette.tomato, in: Capsule()).overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 2))
                                        .offset(x: 6, y: -6)
                                        .contentTransition(.numericText())
                                }
                            }
                        Text(tab.title).font(.system(size: 11, weight: .heavy, design: .rounded))
                    }
                    .foregroundStyle(on ? Palette.ink : Palette.label3)
                    .frame(maxWidth: .infinity, minHeight: Size.minTouch)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
                .accessibilityIdentifier("tab.\(tab.rawValue)")
                .accessibilityValue(badges[tab].map { Text("\($0)") } ?? Text(""))
                .sensoryFeedback(.selection, trigger: on) { _, now in now }
            }
        }
        .frame(height: 70)
        .padding(.horizontal, 6)
        .sticker(radius: 26)
        .padding(.horizontal, 10)
        .padding(.bottom, 4)
    }
}
