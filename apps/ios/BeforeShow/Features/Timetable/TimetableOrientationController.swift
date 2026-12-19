import SwiftUI
import UIKit

/// The timetable viewer temporarily allows rotation; every other surface stays portrait.
@MainActor
final class TimetableOrientationController {
    private weak var scene: UIWindowScene?
    private var isViewingEnabled = false

    func attach(to scene: UIWindowScene) {
        self.scene = scene
        updateSupportedOrientations()
    }

    func setViewingEnabled(_ enabled: Bool) {
        guard isViewingEnabled != enabled else { return }
        isViewingEnabled = enabled
        updateSupportedOrientations()
        if !enabled {
            scene?.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
        }
    }

    private func updateSupportedOrientations() {
        AppInterfaceOrientation.supported = isViewingEnabled ? .allButUpsideDown : .portrait
        var controller = scene?.keyWindow?.rootViewController
        while let current = controller {
            current.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller = current.presentedViewController
        }
    }
}

/// Reads the viewer's own window scene rather than choosing a global foreground window.
struct TimetableOrientationHost: UIViewRepresentable {
    let controller: TimetableOrientationController
    let isEnabled: Bool

    func makeUIView(context: Context) -> SceneView {
        let view = SceneView()
        view.onSceneAvailable = controller.attach(to:)
        return view
    }

    func updateUIView(_ uiView: SceneView, context: Context) {
        controller.setViewingEnabled(isEnabled)
    }

    final class SceneView: UIView {
        var onSceneAvailable: ((UIWindowScene) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let scene = window?.windowScene {
                onSceneAvailable?(scene)
            }
        }
    }
}
