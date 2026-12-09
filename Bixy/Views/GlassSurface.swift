import SwiftUI

extension View {
    /// Liquid Glass on iOS 26 and later; a flat dark fill on iOS 17 and 18.
    /// The glass branch is only compiled with the iOS 26 SDK (Xcode 26), so
    /// older toolchains still build the app.
    @ViewBuilder
    func glassSurface<S: Shape>(in shape: S, fallback: Color = Color(white: 0.14), interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(Glass.regular.interactive(interactive), in: shape)
        } else {
            self.background(fallback, in: shape)
        }
        #else
        self.background(fallback, in: shape)
        #endif
    }
}
