//  ImportRecipeSheet.swift — 06d Importēt recepti (sheet, large). Spec: specs/06-Receptes.md
//  §06d, mockup v2-06d-Importet. Saite | Teksts | Attēls → ai-import → the new recipe opens
//  in the Receptes tab (`router.showRecipeInLibrary`).

import SwiftUI
import PhotosUI
import UIKit

struct ImportRecipeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var kind: ImportKind = .url
    @State private var urlText = ""
    @State private var bodyText = ""
    @State private var pickerItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var imageBase64: String?
    @State private var loadingImage = false
    @State private var importing = false
    @State private var failed = false
    @State private var clipboardHasURL = false
    @State private var spin = false
    @State private var importTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init() {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.lg) {
                    kindSticker
                    StickerSegmented(options: [(ImportKind.url, "Saite"), (ImportKind.text, "Teksts"), (ImportKind.image, "Attēls")],
                                     selection: $kind)
                        .disabled(importing)
                        .riseIn(1)
                    input
                        .riseIn(2)
                    footer
                        .riseIn(3)
                }
                .padding(.horizontal, Space.md)
                .padding(.top, Space.sm)
                .padding(.bottom, Space.xl)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.bg.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                BottomActionBar { importButton }
            }
            .sheetToolbar("Importēt recepti", onCancel: { dismiss() })
            .withRoutes()
        }
        .interactiveDismissDisabled(importing)
        // "Atcelt" while it reads: without this the finished import later closed whatever sheet was
        // open and jumped to Receptes.
        .onDisappear { importTask?.cancel() }
        .onAppear { refreshClipboard() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshClipboard() }
        }
        .onChange(of: kind) { _, _ in failed = false }
        .onChange(of: pickerItem) { _, item in loadImage(item) }
    }

    // MARK: Pieces

    private var kindSymbol: String {
        switch kind {
        case .url: "link"
        case .text: "text.alignleft"
        case .image: "photo"
        }
    }

    private var kindSticker: some View {
        Image(systemName: kindSymbol)
            .font(.system(size: 30, weight: .bold))
            .foregroundStyle(Palette.ink)
            // Spins while importing; stopping snaps back without a reverse spin. Off with Reduce Motion.
            .rotationEffect(.degrees(spin && !reduceMotion ? 360 : 0))
            .animation(spin && !reduceMotion ? Animation.linear(duration: 0.9).repeatForever(autoreverses: false) : nil, value: spin)
            .frame(width: 72, height: 72)
            .sticker(Palette.tomato, radius: 23, shadow: 4)
            .rotationEffect(.degrees(-6))
            .popIn()
            .padding(.top, Space.xs)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var input: some View {
        switch kind {
        case .url: urlInput
        case .text: textInput
        case .image: imageInput
        }
    }

    private var urlInput: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("RECEPTES SAITE")
                .font(.vCaption)
                .foregroundStyle(Palette.label2)
                .tracking(0.4)
                .padding(.leading, 4)
            HStack(spacing: 10) {
                Image(systemName: "link")
                    .fontWeight(.bold)
                    .foregroundStyle(Palette.label2)
                    .accessibilityHidden(true)
                TextField("https://…", text: $urlText)
                    .font(.vBody)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit { if canImport { startImport() } }
                    .accessibilityLabel("Receptes saite")
                    .accessibilityIdentifier("import.url")
                if clipboardHasURL && urlText.isEmpty {
                    PasteButton(payloadType: URL.self) { urls in
                        guard let first = urls.first else { return }
                        let text = first.absoluteString
                        Task { @MainActor in urlText = text }
                    }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.capsule)
                    .tint(Palette.ink)
                    .accessibilityIdentifier("import.paste")
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: Size.field)
            .sticker(radius: Radius.field, shadow: 4)
        }
    }

    private var textInput: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("RECEPTES TEKSTS")
                .font(.vCaption)
                .foregroundStyle(Palette.label2)
                .tracking(0.4)
                .padding(.leading, 4)
            TextField("Ielīmē receptes tekstu", text: $bodyText, axis: .vertical)
                .font(.vBody)
                .lineLimit(6...12)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .sticker(radius: Radius.field, shadow: 4)
                .accessibilityIdentifier("import.text")
        }
    }

    @ViewBuilder private var imageInput: some View {
        VStack(spacing: Space.md) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 340)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
                    .popIn()
                    .accessibilityLabel("Izvēlētais ekrānšāviņš")
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    VButtonLabel(title: "Izvēlēties citu", systemImage: "photo", isLoading: loadingImage)
                }
                .buttonStyle(.vSecondary)
                .disabled(importing)
                .accessibilityIdentifier("import.photo")
            } else {
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    VButtonLabel(title: "Izvēlēties ekrānšāviņu", systemImage: "photo.on.rectangle", isLoading: loadingImage)
                }
                .buttonStyle(.vSecondary)
                .accessibilityIdentifier("import.photo")
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("AI izlasīs recepti un pārvērtīs to Virtuves kārtī. Varēsi to labot.")
                .font(.vSub)
                .foregroundStyle(Palette.label2)
                .fixedSize(horizontal: false, vertical: true)
            if failed {
                Label("Neizdevās nolasīt recepti. Pamēģini citu saiti vai ielīmē tekstu.", systemImage: "exclamationmark.triangle.fill")
                    .font(.vSub)
                    .foregroundStyle(Palette.dangerText)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.slideIn(from: .top))
                    .accessibilityIdentifier("import.error")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .animation(Motion.standard, value: failed)
    }

    private var importButton: some View {
        Button(action: startImport) {
            VButtonLabel(title: importing ? "Lasu recepti…" : "Importēt!", systemImage: "sparkles", isLoading: importing)
        }
        .buttonStyle(.vPrimary)
        .disabled(!canImport || importing)
        .accessibilityIdentifier("import.submit")
    }

    // MARK: Logic

    /// The string sent to ai-import for the current mode, or nil while there is no input.
    private var payload: String? {
        switch kind {
        case .url:
            let t = urlText.trimmed
            guard !t.isEmpty else { return nil }
            return t.contains("://") ? t : "https://" + t
        case .text:
            let t = bodyText.trimmed
            return t.isEmpty ? nil : t
        case .image:
            return imageBase64
        }
    }

    private var canImport: Bool { payload != nil && model.householdID != nil && !loadingImage }

    private func refreshClipboard() {
        clipboardHasURL = UIPasteboard.general.hasURLs
    }

    private func loadImage(_ item: PhotosPickerItem?) {
        guard let item else { return }
        loadingImage = true
        failed = false
        Task { @MainActor in
            let data = try? await item.loadTransferable(type: Data.self)
            guard let data, let picked = UIImage(data: data) else {
                loadingImage = false
                failed = true
                return
            }
            let scaled = ImportImageEncoder.downscale(picked, maxSide: 1600)
            image = scaled
            imageBase64 = scaled.jpegData(compressionQuality: 0.7)?.base64EncodedString()
            loadingImage = false
        }
    }

    private func startImport() {
        guard !importing, let data = payload, let hh = model.householdID else { return }
        let mode = kind
        importing = true
        failed = false
        spin = true
        importTask = Task { @MainActor in
            do {
                let recipe = try await model.backend.aiImportRecipe(hh, kind: mode, data: data)
                model.cache([recipe])
                if Task.isCancelled { return }
                Haptics.success()
                importing = false
                spin = false
                router.showRecipeInLibrary(recipe.id)
                await model.reloadSaved()
            } catch {
                if Task.isCancelled { return }
                importing = false
                spin = false
                failed = true
                Haptics.error()
            }
        }
    }
}

/// Downscales a picked screenshot so the longest side is ≤ `maxSide` px (JPEG goes to ai-import).
private enum ImportImageEncoder {
    static func downscale(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let pixelW = image.size.width * image.scale
        let pixelH = image.size.height * image.scale
        let longest = max(pixelW, pixelH)
        guard longest > maxSide, longest > 0 else { return image }
        let factor = maxSide / longest
        let target = CGSize(width: (pixelW * factor).rounded(), height: (pixelH * factor).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
