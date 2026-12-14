//  People.swift — member avatar, attendance toggles ("Ēd mājās"),
//  member list row.

import SwiftUI

struct MemberAvatar: View {
    let initial: String
    let color: Color
    var size: CGFloat = 32
    var isActive = true        // false = dimmed (not eating tonight)
    var showsRing = false      // ring = selected in toggles

    var body: some View {
        Text(initial)
            .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: Circle())
            .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
            .overlay(alignment: .bottomTrailing) {
                if showsRing {   // V2: "eats tonight" = green check badge
                    Image(systemName: "checkmark").font(.system(size: size * 0.24, weight: .black)).foregroundStyle(.white)
                        .frame(width: size * 0.46, height: size * 0.46)
                        .background(Palette.mint, in: Circle())
                        .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
                        .offset(x: 4, y: 4)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .saturation(isActive ? 1 : 0)
            .opacity(isActive ? 1 : 0.35)
            .accessibilityHidden(true)
    }
}

/// Tap a member to toggle "eats at home tonight". Used on Šovakar and in Ko ēdam?.
struct AttendanceToggle: View {
    let name: String
    let initial: String
    let color: Color
    @Binding var isEating: Bool

    var body: some View {
        Button { withAnimation(Motion.pop) { isEating.toggle() } } label: {
            VStack(spacing: 6) {
                MemberAvatar(initial: initial, color: color, size: 44, isActive: isEating, showsRing: isEating)
                Text(name).font(.vCaption)
                    .foregroundStyle(isEating ? Palette.ink : Palette.label3)
            }
            .frame(minWidth: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 3))
        .sensoryFeedback(.selection, trigger: isEating)
        .accessibilityLabel(Text(name))
        .accessibilityValue(isEating ? Text("Ēd mājās") : Text("Neēd mājās"))
        .accessibilityAddTraits(.isToggle)
    }
}

/// Row on the Mēs tab.
struct MemberRow: View {
    let name: String
    let initial: String
    let color: Color
    let subtitle: String           // "Administrators · vidēja porcija"
    var isMe = false

    var body: some View {
        HStack(spacing: Space.sm) {
            MemberAvatar(initial: initial, color: color, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(name)
                    if isMe {
                        Text("Tu").font(.caption.weight(.semibold)).foregroundStyle(Palette.label2)
                            .padding(.horizontal, 7).frame(height: 20)
                            .background(Palette.fillStrong, in: Capsule())
                    }
                }
                Text(subtitle).font(.footnote).foregroundStyle(Palette.label3)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("People") {
    struct Demo: View {
        @State var a = true; @State var j = true; @State var l = false
        var body: some View {
            HStack {
                AttendanceToggle(name: "Anna", initial: "A", color: Palette.members[0], isEating: $a)
                AttendanceToggle(name: "Jānis", initial: "J", color: Palette.members[1], isEating: $j)
                AttendanceToggle(name: "Līva", initial: "L", color: Palette.members[2], isEating: $l)
            }
            .padding()
            .virtuveAppearance()
        }
    }
    return Demo()
}
