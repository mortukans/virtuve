//  STUB — replaced by the feature implementation.

import SwiftUI

struct OnboardingCover: View {
    var body: some View {
        Text("00a–d Ievads").font(.vTitle).frame(maxWidth: .infinity, maxHeight: .infinity).background(Palette.bg)
    }
}

struct JoinHouseholdSheet: View {
    let code: String?
    var body: some View {
        Text("00e Pievienoties").font(.vTitle).frame(maxWidth: .infinity, maxHeight: .infinity).background(Palette.bg)
    }
}
