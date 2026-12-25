//  ShoppingView.swift — 08a–c Pirkumi: the shared shopping list as an "Iepirkumu misija".
//  08a list (mission card, other-shopper banner, composer, store-order sections, Nopirkts group),
//  08b "Esmu veikalā" store mode (blue header, bigger rows, bought expanded, screen kept awake),
//  08c empty ("Saraksts ir tukšs" / "Misija izpildīta!") with the composer still on top.
//
//  Rows live in a plain `List` (needed for swipe actions). Each row draws its own slice of a
//  sticker group (`shoppingSegment`): the first row of a group has the rounded top, the last
//  row the rounded bottom + hard shadow, rows in between dashed dividers. When a row is swiped
//  it slides out of the group like a native list row.

import SwiftUI

struct ShoppingView: View {
    @Environment(AppModel.self) private var model

    @State private var draft = ""
    @FocusState private var composerFocused: Bool
    /// Immediate store-mode state while the backend call is in flight.
    @State private var storeOverride: Bool?
    /// Items just ticked: they stay (struck through) in their section for a moment before
    /// moving down into "Nopirkts".
    @State private var lingering: Set<String> = []
    @State private var boughtExpanded = false
    @State private var completedThisSession = false
    @State private var celebration = 0
    @State private var showCelebration = false
    @State private var confirmStock = false
    @State private var confirmFinish = false
    @State private var qtyTarget: ShoppingItem?
    @State private var showQtyAlert = false
    @State private var qtyText = ""
    @State private var retrying = false
    /// Rows born while this is true rise in; it closes ~1 s after the list first has items, so
    /// List rows re-created on scroll-back don't replay their entrance (A-05).
    @State private var entranceOpen = true

    init() {}

    // MARK: derived

    private var items: [ShoppingItem] { model.shopping }
    private var storeMode: Bool { storeOverride ?? model.isShoppingNow }
    private var openCount: Int { items.filter { !$0.isBought }.count }
    private var boughtCount: Int { items.filter(\.isBought).count }
    private var boughtItems: [ShoppingItem] { items.filter { $0.isBought && !lingering.contains($0.id) } }
    private var progress: Double { items.isEmpty ? 0 : Double(boughtCount) / Double(items.count) }

    /// Every row below the composer in ONE identity space, so a ticked item keeps its id
    /// ("item.<id>") while it moves from its section into "Nopirkts" — the List animates a move,
    /// not a delete + insert (S-08b-2).
    private var rows: [ShopRow] {
        var out: [ShopRow] = []
        let secs = sections
        for (g, section) in secs.enumerated() {
            out.append(ShopRow(kind: .header(section.category), group: g))
            for (i, item) in section.items.enumerated() {
                out.append(ShopRow(kind: .item(item, bought: false, last: i == section.items.count - 1), group: g))
            }
        }
        if boughtCount > 0 {
            let g = secs.count
            out.append(ShopRow(kind: .boughtHeader, group: g))
            if boughtExpanded || storeMode {
                for item in boughtItems {
                    out.append(ShopRow(kind: .item(item, bought: true, last: false), group: g))
                }
            }
            out.append(ShopRow(kind: .boughtActions, group: g))
        }
        return out
    }

    private var sections: [ShopSection] {
        let visible = items.filter { !$0.isBought || lingering.contains($0.id) }
        return FoodCategory.storeOrder.compactMap { category in
            let rows = visible.filter { $0.category == category }
            return rows.isEmpty ? nil : ShopSection(category: category, items: rows)
        }
    }

    // MARK: body

    var body: some View {
        Group {
            if model.household == nil && model.isLoadingHousehold {
                // Household still being selected: row-shaped placeholders, not 10g.
                VStack(spacing: 0) {
                    ScreenHeader(title: "Pirkumi")
                    loadingView
                }
            } else if model.household == nil {
                VStack(spacing: 0) {
                    ScreenHeader(title: "Pirkumi")
                    NoHouseholdView(color: Palette.sky)
                }
            } else {
                content
            }
        }
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle("Pirkumi")
        .toolbar(.hidden, for: .navigationBar)
    }

    private var content: some View {
        VStack(spacing: 0) {
            if storeMode {
                storeHeader
                    .transition(.slideIn(from: .top))
            } else {
                normalHeader
                    .transition(.opacity)
            }
            listBody
        }
        .animation(Motion.standard, value: storeMode)
        .task(id: items.isEmpty) {
            guard !items.isEmpty, entranceOpen else { return }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            entranceOpen = false
        }
        .overlay { celebrationOverlay }
        .sensoryFeedback(.success, trigger: celebration)
        // Awake only while the list is on screen: store mode left on kept the phone awake everywhere.
        .onChange(of: storeMode) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = storeMode }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .alert("Labot daudzumu", isPresented: $showQtyAlert) {
            TextField("piem., 2 l", text: $qtyText)
            Button("Saglabāt") { saveQuantity() }
            Button("Atcelt", role: .cancel) {}
        } message: {
            Text(qtyTarget?.name ?? "")
        }
    }

    @ViewBuilder private var listBody: some View {
        if items.isEmpty && (model.loadState == .loading || model.loadState == .idle) {
            loadingView
        } else if items.isEmpty && model.loadState == .failed {
            ErrorState(isRetrying: retrying) { retry() }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            list
        }
    }

    // MARK: headers

    private var normalHeader: some View {
        ScreenHeader(title: "Pirkumi", subtitle: openCount > 0 ? Plural.count(openCount, "prece", "preces") : nil) {
            if !items.isEmpty {
                Button { setStore(true) } label: {
                    Label("Esmu veikalā", systemImage: "storefront")
                        .font(.vBody)
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, Space.md)
                        .frame(height: Size.compactButton)
                        .sticker(Palette.surface, radius: Radius.button, shadow: 4)
                }
                .buttonStyle(ChunkyPressStyle(shadow: 4))
                .accessibilityIdentifier("shopping.storeMode")
                .accessibilityHint(Text("Mājinieki redzēs, ka tu iepērcies"))
            }
        }
    }

    private var storeHeader: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Label("MISIJA SĀKTA", systemImage: "storefront")
                    .font(.vCaption)
                    .padding(.horizontal, Space.sm)
                    .frame(height: 32)
                    .background(Palette.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
                Spacer(minLength: 0)
                Button(action: finishTapped) {
                    Label("Pabeidzu", systemImage: "checkmark")
                        .font(.vButton)
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, Space.lg)
                        .frame(height: Size.compactButton)
                        .sticker(Palette.lemon, radius: Radius.compactButton, shadow: 4)
                }
                .buttonStyle(ChunkyPressStyle(shadow: 4))
                .accessibilityIdentifier("shopping.finish")
            }
            Text(remainingTitle)
                .font(.system(size: 44, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .rollingNumber()
                .animation(Motion.fill, value: openCount)
                .accessibilityAddTraits(.isHeader)
                .riseIn(1)
            ShoppingProgressBar(progress: progress, fillIn: true)
            Text("Mājinieki redz, ka tu iepērcies").font(.vSub)
        }
        .padding(.horizontal, Space.lg)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.sky.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.ink).frame(height: Size.outline) }
        .confirmationDialog("Pārvietot nopirkto uz virtuvi?", isPresented: $confirmFinish, titleVisibility: .visible) {
            Button("Pārvietot") { Task { await model.stockBought(); endStore() } }
            Button("Tikai notīrīt") { Task { await model.clearBought(); endStore() } }
            Button("Atcelt", role: .cancel) {}
        }
    }

    private var remainingTitle: String {
        openCount == 0 ? "Viss nopirkts!" : "\(openCount) \(Plural.lv(openCount, "palikusi", "palikušas"))!"
    }

    // MARK: list

    private var list: some View {
        List {
            topRows
            if sections.isEmpty {
                emptyRow
            }
            ForEach(rows) { row in
                shopRow(row)
            }
            Color.clear.frame(height: Space.xl).shoppingListRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await model.refreshAll() }
        .animation(Motion.standard, value: model.shopping)
        .animation(Motion.standard, value: lingering)
        .animation(Motion.standard, value: boughtExpanded)
        .confirmationDialog(stockTitle, isPresented: $confirmStock, titleVisibility: .visible) {
            Button("Pārvietot") { Task { await model.stockBought() } }
            Button("Atcelt", role: .cancel) {}
        }
    }

    @ViewBuilder private var topRows: some View {
        if !storeMode {
            if !items.isEmpty {
                missionCard
                    .padding(.top, Space.xs)
                    .shoppingEntrance(0, entranceOpen)
                    .shoppingListRow()
            } else if let shopper = model.otherShopper {
                shopperBanner(shopper)
                    .padding(Space.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .sticker(Palette.sky)
                    .padding(.top, Space.xs)
                    .shoppingListRow()
            }
            composer
                .padding(.top, Space.md)
                .shoppingEntrance(1, entranceOpen)
                .shoppingListRow()
        }
    }

    private var missionCard: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text(openCount == 0 ? "Misija izpildīta!" : "Iepirkumu misija").font(.vCardTitle)
                Spacer(minLength: Space.xs)
                Text("\(boughtCount)/\(items.count)")
                    .font(.vCardTitle)
                    .monospacedDigit()
                    .rollingNumber()
                    .animation(Motion.fill, value: boughtCount)
            }
            ShoppingProgressBar(progress: progress, fillIn: entranceOpen)
            if let shopper = model.otherShopper {
                shopperBanner(shopper).padding(.top, 2)
            }
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sticker(Palette.sky)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("shopping.mission")
    }

    private func shopperBanner(_ shopper: Shopper) -> some View {
        HStack(spacing: Space.xs) {
            MemberAvatar(initial: String(shopper.name.prefix(1)).uppercased(),
                         color: model.color(forUser: shopper.userId), size: 28)
            Text("\(shopper.name) ir veikalā — pievieno ātri!")
                .font(.vSub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("shopping.otherShopper")
    }

    private var composer: some View {
        HStack(spacing: Space.sm) {
            TextField("Pievienot preci…", text: $draft)
                .font(.vBody)
                .focused($composerFocused)
                .submitLabel(.done)
                .onSubmit(submitComposer)
                .padding(.horizontal, Space.md)
                .frame(minHeight: Size.field)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                    .strokeBorder(composerFocused ? Palette.accent : Palette.ink, lineWidth: composerFocused ? 3 : 2))
                .background(RoundedRectangle(cornerRadius: Radius.field, style: .continuous).fill(Palette.ink).offset(y: 4))
                .accessibilityIdentifier("shopping.composer")
            RoundButton(systemImage: "plus", accessibilityLabel: "Pievienot preci", fill: Palette.accent, size: Size.field) {
                submitComposer()
            }
            .accessibilityIdentifier("shopping.add")
        }
        .padding(.bottom, 4)
    }

    /// One row of a sticker group. Rows of the same group share an entrance index, so each
    /// group rises in as one sticker (mission 0, composer 1, groups 2…).
    @ViewBuilder private func shopRow(_ row: ShopRow) -> some View {
        let entrance = min(2 + row.group, 10)
        switch row.kind {
        case .header(let category):
            categoryHeader(category)
                .shoppingSegment(first: true, last: false)
                .shoppingEntrance(entrance, entranceOpen)
                .shoppingListRow()
        case .item(let item, let bought, let last):
            if bought {
                itemRow(item)
                    .shoppingSegment(first: false, last: false, fill: Palette.mintSoft)
                    .shoppingEntrance(entrance, entranceOpen)
                    .contextMenu { itemMenu(item) }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) { deleteButton(item) }
                    .shoppingListRow()
            } else {
                itemRow(item)
                    .shoppingSegment(first: false, last: last)
                    .shoppingEntrance(entrance, entranceOpen)
                    .contextMenu { itemMenu(item) }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button { toggleClaim(item) } label: {
                            Label(isMine(item) ? "Nepaņemšu" : "Paņemšu", systemImage: "bag")
                        }
                        .tint(Palette.accent)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) { deleteButton(item) }
                    .shoppingListRow()
            }
        case .boughtHeader:
            boughtHeader(expanded: boughtExpanded || storeMode)
                .shoppingSegment(first: true, last: false, fill: Palette.mintSoft)
                .shoppingEntrance(entrance, entranceOpen)
                .shoppingListRow()
        case .boughtActions:
            boughtActions
                .shoppingSegment(first: false, last: true, fill: Palette.mintSoft)
                .shoppingEntrance(entrance, entranceOpen)
                .shoppingListRow()
        }
    }

    private func categoryHeader(_ category: FoodCategory) -> some View {
        Text(category.title)
            .font(.vSub)
            .padding(.horizontal, Space.sm)
            .frame(height: 30)
            .background(category.colors.1, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .accessibilityAddTraits(.isHeader)
    }

    private func itemRow(_ item: ShoppingItem) -> some View {
        let qty = (item.qtyText?.isEmpty == false) ? item.qtyText : nil
        return ShoppingRow(name: item.name, quantity: qty, isBought: item.isBought, claim: claim(for: item),
                           isUnavailable: item.status == .unavailable, storeMode: storeMode) {
            tick(item)
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, storeMode ? 10 : 6)
        .accessibilityIdentifier("shopping.item.\(item.name)")
    }

    @ViewBuilder private func itemMenu(_ item: ShoppingItem) -> some View {
        if !item.isBought {
            Button { toggleClaim(item) } label: {
                Label(isMine(item) ? "Nepaņemšu" : "Paņemšu", systemImage: "bag")
            }
            if item.status == .unavailable {
                Button { patch(item, ShoppingPatch(status: .todo)) } label: {
                    Label("Atjaunot sarakstā", systemImage: "arrow.uturn.backward")
                }
            } else {
                Button { patch(item, ShoppingPatch(status: .unavailable)) } label: {
                    Label("Nav veikalā", systemImage: "xmark.circle")
                }
            }
        }
        Menu {
            ForEach(FoodCategory.storeOrder) { category in
                Button { Task { await model.changeCategory(item, to: category) } } label: {
                    if category == item.category {
                        Label(category.title, systemImage: "checkmark")
                    } else {
                        Text(category.title)
                    }
                }
            }
        } label: {
            Label("Mainīt kategoriju", systemImage: "square.grid.2x2")
        }
        Button {
            qtyTarget = item
            qtyText = item.qtyText ?? ""
            showQtyAlert = true
        } label: {
            Label("Labot daudzumu", systemImage: "pencil")
        }
        Divider()
        Button(role: .destructive) { delete(item) } label: {
            Label("Dzēst", systemImage: "trash")
        }
    }

    private func deleteButton(_ item: ShoppingItem) -> some View {
        Button(role: .destructive) { delete(item) } label: {
            Label("Dzēst", systemImage: "trash")
        }
        .tint(Palette.tomato)
    }

    // MARK: bought group

    private func boughtHeader(expanded: Bool) -> some View {
        Button {
            withAnimation(Motion.standard) { boughtExpanded.toggle() }
        } label: {
            HStack(spacing: Space.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nopirkts · \(boughtCount)")
                        .font(.vCardTitle)
                        .rollingNumber()
                        .animation(Motion.fill, value: boughtCount)
                    Text("Pārvietot uz virtuvi?").font(.vSub).foregroundStyle(Palette.label2)
                }
                Spacer(minLength: Space.xs)
                if !storeMode {
                    Image(systemName: "chevron.down")
                        .font(.headline.weight(.bold))
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(Palette.ink)
            .padding(Space.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!storeMode)
        .accessibilityIdentifier("shopping.bought.toggle")
        .accessibilityValue(expanded ? Text("Atvērts") : Text("Aizvērts"))
    }

    private var boughtActions: some View {
        HStack(spacing: Space.sm) {
            Button { confirmStock = true } label: {
                VButtonLabel(title: "Uz virtuvi", systemImage: "refrigerator")
            }
            .buttonStyle(.vColored(Palette.mint, compact: true))
            .accessibilityIdentifier("shopping.toKitchen")
            Button { Task { await model.clearBought() } } label: {
                VButtonLabel(title: "Notīrīt", systemImage: "trash")
            }
            .buttonStyle(.vCompact)
            .accessibilityIdentifier("shopping.clear")
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.md + 4)
    }

    private var stockTitle: String {
        "Pārvietot \(boughtCount) \(Plural.lv(boughtCount, "produktu", "produktus")) uz virtuvi?"
    }

    // MARK: empty / loading

    private var emptyRow: some View {
        let done = completedThisSession || boughtCount > 0
        return EmptyState(
            title: done ? "Misija izpildīta!" : "Saraksts ir tukšs",
            systemImage: "cart",
            message: done
                ? "Saraksts ir tukšs. Pievieno preces šeit vai ar „Pievienot trūkstošo” jebkurā receptē."
                : "Pievieno preces šeit vai ar „Pievienot trūkstošo” jebkurā receptē. Visi mājinieki redz vienu sarakstu.",
            color: Palette.sky
        ) {
            EmptyView()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.xxl)
        .accessibilityIdentifier("shopping.empty")
        .shoppingListRow()
    }

    private var loadingView: some View {
        ScrollView {
            VStack(spacing: Space.lg) {
                ForEach(0..<2, id: \.self) { _ in
                    StickerGroup {
                        ForEach(0..<3, id: \.self) { i in
                            if i > 0 { DashedDivider() }
                            ShoppingRow(name: "Ielādē preci", quantity: "1 gab.") {}
                                .padding(.horizontal, Space.md)
                                .padding(.vertical, 6)
                        }
                    }
                }
            }
            .padding(.top, Space.md)
            .redacted(reason: .placeholder)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var celebrationOverlay: some View {
        if showCelebration {
            ZStack {
                ConfettiView().id(celebration).ignoresSafeArea()
                Text("Misija izpildīta!")
                    .font(.vTitle)
                    .padding(.horizontal, Space.lg)
                    .padding(.vertical, Space.sm)
                    .sticker(Palette.lemon, radius: Radius.card)
                    .rotationEffect(.degrees(-6))
                    .popIn()
            }
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }

    // MARK: actions

    private func claim(for item: ShoppingItem) -> ShoppingRow.Claim {
        guard item.status == .claimed, let by = item.claimedBy else { return ShoppingRow.Claim.none }
        if by == model.userID { return .me }
        let name = item.claimedByName ?? model.memberByUser(by)?.displayName ?? "?"
        return .member(initial: String(name.prefix(1)).uppercased(), color: model.color(forUser: by))
    }

    private func isMine(_ item: ShoppingItem) -> Bool {
        item.status == .claimed && item.claimedBy != nil && item.claimedBy == model.userID
    }

    private func toggleClaim(_ item: ShoppingItem) {
        Haptics.selection()
        patch(item, ShoppingPatch(claim: !isMine(item)))
    }

    private func patch(_ item: ShoppingItem, _ patch: ShoppingPatch) {
        Task { await model.updateShopping(item, patch) }
    }

    private func delete(_ item: ShoppingItem) {
        lingering.remove(item.id)
        Task { await model.deleteShopping(item) }
    }

    private func tick(_ item: ShoppingItem) {
        if item.isBought {
            lingering.remove(item.id)
        } else {
            // "Nav veikalā" items don't block the win.
            let othersOpen = items.contains { $0.id != item.id && !$0.isBought && $0.status != .unavailable }
            let wasLast = !othersOpen
            lingering.insert(item.id)
            if wasLast { celebrate() }
            let id = item.id
            Task {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                withAnimation(Motion.standard) { _ = lingering.remove(id) }
            }
        }
        Task { await model.toggleBought(item) }
    }

    private func celebrate() {
        completedThisSession = true
        celebration += 1
        withAnimation(Motion.pop) { showCelebration = true }
        let current = celebration
        Task {
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if celebration == current {
                withAnimation(Motion.standard) { showCelebration = false }
            }
        }
    }

    private func submitComposer() {
        let text = draft.trimmed
        guard !text.isEmpty else { return }
        draft = ""
        composerFocused = true
        Haptics.light()
        Task { await model.addShopping(text) }
    }

    private func saveQuantity() {
        guard let item = qtyTarget else { return }
        let text = qtyText.trimmed
        qtyTarget = nil
        guard text != (item.qtyText ?? "") else { return }
        patch(item, ShoppingPatch(qtyText: text))
    }

    private func setStore(_ on: Bool) {
        storeOverride = on
        Task {
            await model.setStoreMode(on)
            storeOverride = nil
        }
    }

    private func endStore() { setStore(false) }

    private func finishTapped() {
        if boughtCount > 0 {
            confirmFinish = true
        } else {
            endStore()
        }
    }

    private func retry() {
        retrying = true
        Task {
            await model.refreshAll()
            retrying = false
        }
    }
}

// MARK: - Pieces

private struct ShopSection: Identifiable {
    let category: FoodCategory
    let items: [ShoppingItem]
    var id: FoodCategory { category }
}

/// One List row below the composer. `id` is stable per item, whichever group it sits in.
private struct ShopRow: Identifiable {
    enum Kind {
        case header(FoodCategory)
        case item(ShoppingItem, bought: Bool, last: Bool)
        case boughtHeader
        case boughtActions
    }
    let kind: Kind
    /// Sticker group index (sections in store order, then "Nopirkts").
    let group: Int

    var id: String {
        switch kind {
        case .header(let category): return "header.\(category.rawValue)"
        case .item(let item, _, _): return "item.\(item.id)"
        case .boughtHeader: return "bought.header"
        case .boughtActions: return "bought.actions"
        }
    }
}

/// Entrance decided once, when the row is born: a row re-created after the entrance window
/// (List scroll-back, store-mode switch) appears without replaying `riseIn`.
private struct ShoppingEntrance: ViewModifier {
    let index: Int
    @State private var animate: Bool

    init(index: Int, animate: Bool) {
        self.index = index
        _animate = State(initialValue: animate)
    }

    @ViewBuilder func body(content: Content) -> some View {
        if animate { content.riseIn(index) } else { content }
    }
}

/// White track, lemon fill, ink outlines. Fills with `Motion.fill` — from 0 on appear
/// (`fillIn`), then from the old value to the new one.
private struct ShoppingProgressBar: View {
    let progress: Double
    @State private var filled: Bool

    init(progress: Double, fillIn: Bool) {
        self.progress = progress
        _filled = State(initialValue: !fillIn)
    }

    var body: some View {
        GeometryReader { geo in
            let clamped = filled ? max(0, min(1, progress)) : 0
            let width = clamped * max(0, geo.size.width - 6)
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.surface)
                if clamped > 0 {
                    Capsule()
                        .fill(Palette.lemon)
                        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
                        .frame(width: max(width, 18))
                        .padding(3)
                }
            }
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
        }
        .frame(height: 24)
        .animation(Motion.fill, value: progress)
        .onAppear {
            guard !filled else { return }
            withAnimation(Motion.fill.delay(0.15)) { filled = true }
        }
        .accessibilityElement()
        .accessibilityLabel(Text("Nopirkts"))
        .accessibilityValue(Text("\(Int((max(0, min(1, progress)) * 100).rounded())) %"))
    }
}

/// One row's slice of a sticker group: fill, side outlines, rounded top (first) / bottom +
/// hard shadow (last), dashed divider above non-first rows.
private struct ShoppingSegment: ViewModifier {
    let first: Bool
    let last: Bool
    let fill: Color

    func body(content: Content) -> some View {
        let r = Radius.group
        let shape = UnevenRoundedRectangle(topLeadingRadius: first ? r : 0,
                                           bottomLeadingRadius: last ? r : 0,
                                           bottomTrailingRadius: last ? r : 0,
                                           topTrailingRadius: first ? r : 0,
                                           style: .circular)
        return content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(fill))
            .overlay(alignment: .top) {
                if !first { DashedDivider().padding(.horizontal, Size.outline) }
            }
            .overlay(ShoppingSegmentBorder(first: first, last: last, radius: r)
                .stroke(Palette.ink, lineWidth: Size.outline))
            .padding(.bottom, last ? 4 : 0)
            .background(alignment: .top) {
                if last { shape.fill(Palette.ink).padding(.top, 4) }
            }
            .padding(.top, first ? Space.md : 0)
    }
}

/// Open outline path: both sides always, the top edge only for the first row and the bottom
/// edge only for the last row, so stacked rows read as one outlined group.
private struct ShoppingSegmentBorder: Shape {
    let first: Bool
    let last: Bool
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let inset = Size.outline / 2
        let minX = rect.minX + inset, maxX = rect.maxX - inset
        let minY = rect.minY + inset, maxY = rect.maxY - inset
        let maxRadius = (first && last) ? (rect.height - 2 * inset) / 2 : (rect.height - 2 * inset)
        let r = max(0, min(radius - inset, maxRadius))
        let top = first ? minY + r : rect.minY
        let bottom = last ? maxY - r : rect.maxY

        var p = Path()
        p.move(to: CGPoint(x: minX, y: bottom))
        p.addLine(to: CGPoint(x: minX, y: top))
        if first {
            p.addArc(tangent1End: CGPoint(x: minX, y: minY), tangent2End: CGPoint(x: minX + r, y: minY), radius: r)
            p.addLine(to: CGPoint(x: maxX - r, y: minY))
            p.addArc(tangent1End: CGPoint(x: maxX, y: minY), tangent2End: CGPoint(x: maxX, y: minY + r), radius: r)
        } else {
            p.move(to: CGPoint(x: maxX, y: rect.minY))
        }
        p.addLine(to: CGPoint(x: maxX, y: bottom))
        if last {
            p.addArc(tangent1End: CGPoint(x: maxX, y: maxY), tangent2End: CGPoint(x: maxX - r, y: maxY), radius: r)
            p.addLine(to: CGPoint(x: minX + r, y: maxY))
            p.addArc(tangent1End: CGPoint(x: minX, y: maxY), tangent2End: CGPoint(x: minX, y: maxY - r), radius: r)
        }
        return p
    }
}

fileprivate extension View {
    /// Plain List row without system chrome (clear background, no separator, side margins).
    func shoppingListRow() -> some View {
        self
            .listRowInsets(EdgeInsets(top: 0, leading: Space.md, bottom: 0, trailing: Space.md))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    func shoppingSegment(first: Bool, last: Bool, fill: Color = Palette.surface) -> some View {
        modifier(ShoppingSegment(first: first, last: last, fill: fill))
    }

    func shoppingEntrance(_ index: Int, _ animate: Bool) -> some View {
        modifier(ShoppingEntrance(index: index, animate: animate))
    }
}
