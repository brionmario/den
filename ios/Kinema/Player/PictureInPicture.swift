import Perception
import AetherEngine
import AVKit
import Combine
import SwiftUI

/**
 * Picture in Picture on whichever route the engine picked: around its own
 * AVPlayerLayer on the native route, or the controller it builds on the
 * software route (rebuilt on every change). Tells the engine when the window
 * is up, which keeps the pipeline alive in the background.
 */
@MainActor
@Perceptible
final class PictureInPicture: NSObject, AVPictureInPictureControllerDelegate {
    private(set) var possible = false
    private(set) var active = false
    @PerceptionIgnored private var controller: AVPictureInPictureController?
    @PerceptionIgnored private var possibleWatch: NSKeyValueObservation?
    @PerceptionIgnored private var bag = Set<AnyCancellable>()
    @PerceptionIgnored private weak var engine: AetherEngine?
    /// What the controller was built around: the native layer or the software source.
    @PerceptionIgnored private var builtFor: AnyObject?
    /// The player screen hides itself while the window is up, and comes back with it.
    @PerceptionIgnored var onRestore: (() -> Void)?

    func attach(_ engine: AetherEngine) {
        self.engine = engine
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        Publishers.CombineLatest(engine.$videoRoute, engine.$softwarePiPSource.map { $0 != nil })
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _ in self?.rebuild() }
            .store(in: &bag)
        engine.$hasFirstFrameReadyForDisplay
            .receive(on: RunLoop.main)
            .filter { $0 }
            .sink { [weak self] _ in self?.rebuild() }
            .store(in: &bag)
    }

    func detach() {
        controller?.stopPictureInPicture()
        controller = nil
        builtFor = nil
        possibleWatch = nil
        bag.removeAll()
        engine?.pictureInPictureActive = false
        active = false
        possible = false
    }

    private func rebuild() {
        guard let engine else { return }
        // Only a new layer or source gets a new controller: AVKit keeps observing the old one's
        // layer, and releasing a controller it still observes crashes.
        let basis: AnyObject? = engine.nativePlayerLayer ?? engine.softwarePiPSource
        if basis === builtFor { return }
        builtFor = basis
        let next: AVPictureInPictureController?
        if let layer = engine.nativePlayerLayer {
            next = AVPictureInPictureController(playerLayer: layer)
        } else if let source = engine.softwarePiPSource {
            next = source.makePictureInPictureController()
        } else {
            next = nil
        }
        controller = next
        next?.delegate = self
        next?.canStartPictureInPictureAutomaticallyFromInline = true
        possibleWatch = next?.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] c, _ in
            let value = c.isPictureInPicturePossible
            Task { @MainActor in self?.possible = value }
        }
        if next == nil { possible = false }
    }

    func toggle() {
        guard let controller else { return }
        if controller.isPictureInPictureActive { controller.stopPictureInPicture() } else { controller.startPictureInPicture() }
    }

    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            engine?.pictureInPictureActive = true
            active = true
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            engine?.pictureInPictureActive = false
            active = false
        }
    }

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        MainActor.assumeIsolated {
            engine?.pictureInPictureActive = false
            active = false
        }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        MainActor.assumeIsolated { onRestore?() }
        completionHandler(true)
    }
}

/// The system's AirPlay button.
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = UIColor(Palette.accent)
        view.prioritizesVideoDevices = true
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
