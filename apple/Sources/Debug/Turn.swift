#if targetEnvironment(simulator)
import UIKit

/// `-turn 1` starts on its side, for pictures of every layout: a script can't turn a simulator.
@MainActor enum Turn {
    static func asked() async {
        guard UserDefaults.standard.bool(forKey: "turn") else { return }
        for s in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) { s.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) }
    }
}
#endif
