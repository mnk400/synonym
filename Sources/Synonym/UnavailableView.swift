import SwiftUI
import SynonymKit

/// In place of the drop zone when this Mac can't name images. History still works.
struct UnavailableView: View {
    let reason: Naming.Unavailable

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: reason == .preparing ? "apple.intelligence" : "apple.intelligence.badge.xmark")
        } description: {
            Text(message)
        } actions: {
            if reason != .ineligible {
                Button("Open System Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension")!)
                }
            }
        }
        .padding([.horizontal, .bottom], 16)
    }

    private var title: String {
        switch reason {
        case .off: "Apple Intelligence Is Off"
        case .preparing: "Apple Intelligence Is Getting Ready"
        case .ineligible: "Apple Intelligence Isn’t Available"
        }
    }

    private var message: String {
        switch reason {
        case .off: "Synonym names images with Apple Intelligence. Turn it on to start."
        case .preparing: "Its model is still downloading. Synonym can name images once it’s done."
        case .ineligible: "Synonym names images with Apple Intelligence, which this Mac can’t run."
        }
    }
}
