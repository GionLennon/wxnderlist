import SwiftUI
import WxCore

/// What's behind a list: the account theme's ground colour.
struct ListBackground: View {
    /// The theme's bg.base.
    let ground: String

    var body: some View {
        Color(css: ground)
            .ignoresSafeArea()
    }
}
