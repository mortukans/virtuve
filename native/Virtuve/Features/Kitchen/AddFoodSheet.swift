//  AddFoodSheet.swift — 07c Jauns produkts (sheet, large). Mockup v2-07c-Jauns-produkts,
//  spec specs/07-Virtuve.md §07c. The form itself is `KitchenFoodForm` (shared with 07d Labot).
//  "Pievienot" → model.addFood → dismiss → toast "{Name} pievienots" + "Pievienot vēl".

import SwiftUI

struct AddFoodSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var draft = KitchenFoodDraft()
    @State private var saving = false

    init() {}

    var body: some View {
        NavigationStack {
            KitchenFoodForm(draft: $draft, pool: KitchenFoodCatalog.pool(model.inventory))
                .sheetToolbar("Jauns produkts",
                              onCancel: { dismiss() },
                              trailingTitle: "Pievienot",
                              trailingDisabled: !draft.isValid || model.householdID == nil,
                              trailingLoading: saving,
                              onTrailing: add)
                .withRoutes()
        }
        .interactiveDismissDisabled(saving)
    }

    private func add() {
        guard draft.isValid, !saving else { return }
        let new = draft.asDraft
        saving = true
        Task { @MainActor in
            let ok = await model.addFood([new])
            saving = false
            guard ok else { return }
            Haptics.success()
            dismiss()
            let r = router
            model.toast("\(new.name) pievienots", actionTitle: "Pievienot vēl") {
                r.present(.addFood)
            }
        }
    }
}
