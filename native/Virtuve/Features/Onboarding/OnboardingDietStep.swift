//  OnboardingDietStep.swift — 00b "Vai kaut ko neēdat?"
//  Diet chips (multi-select, `DietKey.plural`) + "Neēdam" tag field; new tags pop in.

import SwiftUI

struct OnboardingDietStep: View {
    let draft: OnboardingDraft
    let onBack: () -> Void
    let onNext: () -> Void

    @State private var newTag = ""
    @FocusState private var tagFocused: Bool

    var body: some View {
        OnboardingStepScaffold(step: 1, onBack: onBack, onSkip: onNext) {
            OnboardingTitle(title: "Vai kaut ko neēdat?",
                            subtitle: "Katram mājiniekam vēlāk varēsi norādīt sīkāk.",
                            symbol: "leaf", tint: Palette.mint)

            OnboardingSectionTitle(text: "Uzturs")
                .padding(.top, Space.xl)
                .padding(.bottom, Space.sm)
                .riseIn(1)
            dietChips
                .riseIn(2)

            OnboardingSectionTitle(text: "Neēdam")
                .padding(.top, Space.xl)
                .padding(.bottom, Space.sm)
                .riseIn(3)
            tagInput
                .riseIn(4)
            tags
        } bottom: {
            Button {
                addTag()
                tagFocused = false
                onNext()
            } label: {
                VButtonLabel(title: "Tālāk", systemImage: "arrow.right")
            }
            .buttonStyle(.vPrimary)
            .accessibilityIdentifier("onboarding.next.diet")
        }
    }

    // MARK: diet

    private var dietChips: some View {
        FlowLayout(spacing: Space.sm) {
            ForEach(DietKey.allCases) { diet in
                let on = draft.diets.contains(diet)
                Chip(title: diet.plural, systemImage: on ? "checkmark" : nil, isSelected: on) {
                    withAnimation(Motion.pop) { draft.toggleDiet(diet) }
                }
                .accessibilityIdentifier("onboarding.diet.\(diet.rawValue)")
            }
        }
        .padding(.bottom, 3)
    }

    // MARK: never-eat tags

    private var tagInput: some View {
        HStack(spacing: Space.sm) {
            TextField("piem., sēnes", text: $newTag)
                .font(.vBody)
                .focused($tagFocused)
                .submitLabel(.done)
                .textInputAutocapitalization(.sentences)
                .onSubmit(addTag)
                .padding(.horizontal, Space.md)
                .frame(minHeight: Size.field)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                        .strokeBorder(tagFocused ? Palette.accent : Palette.ink, lineWidth: tagFocused ? 3 : 2)
                )
                .background(
                    RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                        .fill(Palette.ink).offset(y: 3)
                )
                .accessibilityIdentifier("onboarding.never.field")

            RoundButton(systemImage: "plus", accessibilityLabel: "Pievienot", fill: Palette.accent,
                        size: Size.field, action: addTag)
                .accessibilityIdentifier("onboarding.never.add")
        }
    }

    @ViewBuilder
    private var tags: some View {
        if !draft.never.isEmpty {
            FlowLayout(spacing: Space.sm) {
                ForEach(draft.never, id: \.self) { tag in
                    TagChip(title: tag, tint: Palette.tomatoSoft) {
                        remove(tag)
                    }
                    .popIn()
                    // Add pops in (popIn); remove pops out the same way (00b, tag add/remove = pop).
                    .transition(.asymmetric(insertion: .identity,
                                            removal: .scale(scale: 0.4).combined(with: .opacity)))
                    .accessibilityIdentifier("onboarding.never.tag.\(tag)")
                }
            }
            .padding(.top, Space.md)
            .padding(.bottom, 3)
        }
    }

    private func addTag() {
        let text = newTag.trimmed
        guard !text.isEmpty else { return }
        let folded = text.folded
        if !draft.never.contains(where: { $0.folded == folded }) {
            withAnimation(Motion.pop) { draft.never.append(text) }
            Haptics.selection()
        }
        newTag = ""
    }

    private func remove(_ tag: String) {
        withAnimation(Motion.pop) { draft.never.removeAll { $0 == tag } }
        Haptics.selection()
    }
}
