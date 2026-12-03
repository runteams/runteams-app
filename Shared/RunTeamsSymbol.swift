import SwiftUI

struct RunTeamsSymbol: View {
    var body: some View {
        Image(.runTeamsSymbol)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}
