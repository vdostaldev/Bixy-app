import SceneKit
import SwiftUI
import simd

/// SceneKit view of the bust. Renders at up to 30 fps and only while `isActive`
/// (app in the foreground and Home tab visible) and the view is on screen.
/// When inactive it keeps showing the last frame and does no GPU work.
struct HeadSceneView: UIViewRepresentable {
    let pose: HeadPoseStore
    var isActive: Bool
    /// Share of the view's height above the control panel (0...1).
    var openFraction: CGFloat = 0.62

    func makeCoordinator() -> HeadRenderer {
        HeadRenderer(pose: pose)
    }

    func makeUIView(context: Context) -> HeadSCNView {
        let rig = HeadRig.shared
        let view = HeadSCNView(frame: .zero)
        view.scene = rig.scene
        view.pointOfView = rig.cameraNode
        view.delegate = context.coordinator
        view.backgroundColor = HeadRig.background
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 30
        view.allowsCameraControl = false
        view.isUserInteractionEnabled = false
        view.wantsPlaying = isActive
        view.openFraction = openFraction
        return view
    }

    func updateUIView(_ view: HeadSCNView, context: Context) {
        view.wantsPlaying = isActive
        view.openFraction = openFraction
    }

    static func dismantleUIView(_ view: HeadSCNView, coordinator: HeadRenderer) {
        view.wantsPlaying = false
        view.delegate = nil
        view.scene = nil
    }
}

/// SCNView that decides for itself when to render. SwiftUI only says whether
/// rendering is wanted; the view also requires a window, and restarts its
/// render loop when it joins a window or the app becomes active, because a
/// loop started before the view had a window or a size can stay stopped
/// and leave the view black.
final class HeadSCNView: SCNView {
    var wantsPlaying = false {
        didSet { if wantsPlaying != oldValue { refresh(restart: false) } }
    }

    var openFraction: CGFloat = 0.62 {
        didSet { if openFraction != oldValue { reframe(animated: true) } }
    }

    private var observers: [NSObjectProtocol] = []

    override init(frame: CGRect, options: [String: Any]? = nil) {
        super.init(frame: frame, options: options)
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh(restart: true) })
        observers.append(center.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.stop() })
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refresh(restart: true)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // First real size: frame the bust for this shape and draw a frame.
        reframe(animated: false)
        if bounds.width > 0, bounds.height > 0 { setNeedsDisplay() }
    }

    private func reframe(animated: Bool) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        HeadRig.shared.frame(
            aspect: Float(bounds.width / bounds.height),
            openFraction: Float(openFraction),
            animated: animated)
    }

    private var canPlay: Bool {
        wantsPlaying && window != nil && UIApplication.shared.applicationState != .background
    }

    private func refresh(restart: Bool) {
        guard canPlay else { stop(); return }
        if restart && isPlaying {
            isPlaying = false
        }
        rendersContinuously = true
        isPlaying = true
        setNeedsDisplay()
    }

    private func stop() {
        guard isPlaying || rendersContinuously else { return }
        isPlaying = false
        rendersContinuously = false
    }
}

/// Runs on the SceneKit render thread: eases the head toward the latest pose.
final class HeadRenderer: NSObject, SCNSceneRendererDelegate {
    private let pose: HeadPoseStore
    private var current = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    private var lastTime: TimeInterval = 0

    /// Smoothing time constant: low enough to feel live, high enough to hide car vibration.
    private let smoothing: Double = 0.09

    init(pose: HeadPoseStore) {
        self.pose = pose
    }

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let dt = lastTime == 0 ? 1.0 / 30.0 : min(0.2, max(0, time - lastTime))
        lastTime = time
        let alpha = Float(1 - exp(-dt / smoothing))
        var target = pose.get()
        if simd_dot(current.vector, target.vector) < 0 {
            target = simd_quatf(vector: -target.vector)
        }
        current = simd_normalize(simd_slerp(current, target, alpha))
        HeadRig.shared.apply(headPose: current)
    }
}
