import UIKit
import SceneKit
import ARKit
import AVFoundation

private struct Hit {
    let panel: Panel
    let point: CGPoint
    let world: simd_float3
}

final class MainViewController: UIViewController, ARSessionDelegate {
    private let session = ARSession()
    private let scene = SCNScene()
    private let content = UIView()
    private let ciContext = CIContext()
    private var cameraLayers: [CALayer] = []
    private var views: [SCNView] = []
    private let head = SCNNode()
    private var eyes: [SCNNode] = []
    private let cursor = SCNNode()
    private let hand = HandTracker()
    private let voice = VoiceInput()
    private let keyboard = Keyboard()
    private var menu: MainMenu!
    private var windows: [FloatingWindow] = []
    private var timer: Timer?
    private var intrinsics = simd_float3x3(1)
    private var imageSize = CGSize(width: 1920, height: 1440)
    private var needsRecenter = true
    private var frameCount = 0

    // حالة الإدخال
    private var handPoint: CGPoint?
    private var handSeen = Date.distantPast
    private var pinched = false
    private var pressed: Panel?
    private var pressPoint = CGPoint.zero
    private var lastPoint = CGPoint.zero
    private var scrolled = false
    private var gazeKey = ""
    private var gazeStart = Date()
    private var gazeFired = false

    var gazeEnabled = true
    var handEnabled = true
    var stereo = false { didSet { view.setNeedsLayout() } }
    var curvedScreens = true {
        didSet { windows.forEach { $0.curved = curvedScreens; $0.layout() } }
    }
    var environment = VREnvironment.room {
        didSet {
            scene.background.contents = environment.background
            cameraLayers.forEach { $0.isHidden = environment != .room }
        }
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscapeRight }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        content.backgroundColor = .black
        view.addSubview(content)

        for i in 0..<2 {
            let layer = CALayer()
            layer.contentsGravity = .resizeAspectFill
            layer.masksToBounds = true
            content.layer.addSublayer(layer)
            cameraLayers.append(layer)

            let camera = SCNCamera()
            camera.zNear = 0.01
            camera.projectionDirection = .vertical
            let eye = SCNNode()
            eye.camera = camera
            eye.simdPosition = simd_float3(i == 0 ? -0.032 : 0.032, 0, 0)
            head.addChildNode(eye)
            eyes.append(eye)

            let v = SCNView()
            v.scene = scene
            v.pointOfView = eye
            v.backgroundColor = .clear
            v.antialiasingMode = .multisampling2X
            v.rendersContinuously = true
            v.isPlaying = true
            content.addSubview(v)
            views.append(v)
        }
        scene.rootNode.addChildNode(head)

        let ball = SCNSphere(radius: 0.007)
        ball.firstMaterial?.lightingModel = .constant
        ball.firstMaterial?.diffuse.contents = UIColor.white
        ball.firstMaterial?.readsFromDepthBuffer = false
        cursor.geometry = ball
        cursor.renderingOrder = 100
        scene.rootNode.addChildNode(cursor)

        menu = MainMenu(controller: self)
        scene.rootNode.addChildNode(menu)

        // الضغط على الشاشة (أو زر النظارة) = اختيار ما تنظر إليه
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(screenTapped)))
        let long = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        view.addGestureRecognizer(long)

        hand.onUpdate = { [weak self] point, pinch in self?.handUpdate(point, pinch) }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        session.delegate = self
        session.run(ARWorldTrackingConfiguration())
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15, repeats: true) { [weak self] _ in
            self?.windows.forEach { ($0 as? BrowserWindow)?.refresh() }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        content.frame = view.bounds
        let b = view.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in 0..<2 {
            let w = stereo ? b.width / 2 : b.width
            let r = CGRect(x: stereo ? CGFloat(i) * w : 0, y: 0, width: w, height: b.height)
            views[i].frame = r
            cameraLayers[i].frame = r
            views[i].isHidden = !stereo && i == 1
            cameraLayers[i].isHidden = (!stereo && i == 1) || environment != .room
        }
        CATransaction.commit()
        eyes[0].simdPosition.x = stereo ? -0.032 : 0
        updateProjection()
    }

    private func updateProjection() {
        let size = views[0].bounds.size
        guard size.width > 0, intrinsics[0][0] > 1 else { return }
        let scale = max(size.width / imageSize.width, size.height / imageSize.height)
        let focal = CGFloat(intrinsics[1][1]) * scale
        let fov = 2 * atan(size.height / 2 / focal) * 180 / .pi
        eyes.forEach { $0.camera?.fieldOfView = fov }
    }

    // MARK: ARKit

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        head.simdTransform = frame.camera.transform
        intrinsics = frame.camera.intrinsics
        imageSize = frame.camera.imageResolution
        frameCount += 1
        if frameCount % 60 == 1 { updateProjection() }
        if needsRecenter, frameCount > 15 { recenter() }

        if environment == .room, frameCount % 2 == 0 {
            let image = CIImage(cvPixelBuffer: frame.capturedImage)
            if let cg = ciContext.createCGImage(image, from: image.extent) {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                cameraLayers.forEach { $0.contents = cg }
                CATransaction.commit()
            }
        }
        if handEnabled, frameCount % 3 == 0 { hand.process(frame.capturedImage) }
        updatePointer()
    }

    // MARK: المؤشر

    private var gazeRay: Ray {
        Ray(origin: head.simdWorldPosition, dir: simd_normalize(head.simdWorldFront))
    }

    private var handRay: Ray? {
        guard handEnabled, let p = handPoint, Date().timeIntervalSince(handSeen) < 0.4 else { return nil }
        let px = Float(p.x * imageSize.width), py = Float((1 - p.y) * imageSize.height)
        let local = simd_float3((px - intrinsics[2][0]) / intrinsics[0][0],
                                -(py - intrinsics[2][1]) / intrinsics[1][1], -1)
        let dir = simd_act(head.simdWorldOrientation, local)
        return Ray(origin: head.simdWorldPosition, dir: simd_normalize(dir))
    }

    private func hit(_ ray: Ray) -> Hit? {
        let from = SCNVector3(ray.origin)
        let to = SCNVector3(ray.origin + ray.dir * 10)
        let results = scene.rootNode.hitTestWithSegment(from: from, to: to,
            options: [SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.all.rawValue,
                      SCNHitTestOption.backFaceCulling.rawValue: false])
        let sorted = results.filter { $0.node is Panel }.sorted {
            simd_distance(simd_float3($0.worldCoordinates), ray.origin) <
            simd_distance(simd_float3($1.worldCoordinates), ray.origin)
        }
        guard let r = sorted.first, let panel = r.node as? Panel else { return nil }
        let uv = r.textureCoordinates(withMappingChannel: 0)
        return Hit(panel: panel, point: panel.point(fromUV: uv), world: simd_float3(r.worldCoordinates))
    }

    private func updatePointer() {
        let usingHand = handRay != nil
        let ray = handRay ?? gazeRay
        let target = hit(ray)
        cursor.simdPosition = target.map { $0.world - ray.dir * 0.01 } ?? ray.origin + ray.dir * 1.2
        cursor.isHidden = !usingHand && !gazeEnabled

        if usingHand {
            gazeKey = ""
            cursor.simdScale = simd_float3(repeating: pinched ? 0.6 : 1)
            if pinched, let pressed {
                if pressed.onDrag != nil {
                    pressed.onDrag?(ray)
                } else if let t = target, t.panel === pressed {
                    let dx = lastPoint.x - t.point.x, dy = lastPoint.y - t.point.y
                    if hypot(t.point.x - pressPoint.x, t.point.y - pressPoint.y) > 30 { scrolled = true }
                    if scrolled { pressed.onScroll?(dx * 1.5, dy * 1.5, t.point) }
                    lastPoint = t.point
                }
            }
        } else {
            gaze(target)
        }
    }

    /// تثبيت النظر على زر لمدة ثانية ونصف يضغطه
    private func gaze(_ target: Hit?) {
        guard gazeEnabled, pressed == nil, let target else {
            gazeKey = ""
            cursor.simdScale = simd_float3(repeating: 1)
            return
        }
        // فقط الأزرار، حتى لا يضغط على صفحات الويب من تلقاء نفسه
        let panel = target.panel
        guard let spot = panel.hotspots.first(where: { $0.rect.contains(target.point) }) else {
            gazeKey = ""
            cursor.simdScale = simd_float3(repeating: 1)
            return
        }
        let key = "\(ObjectIdentifier(panel).hashValue)-\(spot.rect)"
        if key != gazeKey {
            gazeKey = key
            gazeStart = Date()
            gazeFired = false
        }
        let progress = Float(Date().timeIntervalSince(gazeStart) / 1.5)
        cursor.simdScale = simd_float3(repeating: gazeFired ? 1 : 1 + min(progress, 1) * 1.5)
        if progress >= 1, !gazeFired {
            gazeFired = true
            spot.action()
        }
    }

    private func handUpdate(_ point: CGPoint?, _ pinch: Bool) {
        if let point {
            // تنعيم الحركة
            if let old = handPoint {
                handPoint = CGPoint(x: old.x * 0.4 + point.x * 0.6, y: old.y * 0.4 + point.y * 0.6)
            } else {
                handPoint = point
            }
            handSeen = Date()
        }
        if pinch == pinched { return }
        pinched = pinch
        if pinch, let ray = handRay, let h = hit(ray) {
            pressed = h.panel
            pressPoint = h.point
            lastPoint = h.point
            scrolled = false
            h.panel.onDragBegan?(ray)
        } else if !pinch {
            if let pressed, pressed.onDrag == nil, !scrolled { pressed.click(at: pressPoint) }
            pressed = nil
        }
    }

    @objc private func screenTapped() {
        if let h = hit(gazeRay) { h.panel.click(at: h.point) }
    }

    /// ضغطة مطولة على الشاشة = سحب ما تنظر إليه
    @objc private func longPressed(_ g: UILongPressGestureRecognizer) {
        switch g.state {
        case .began:
            if let h = hit(gazeRay), h.panel.onDrag != nil {
                pressed = h.panel
                h.panel.onDragBegan?(gazeRay)
            }
        case .changed:
            pressed?.onDrag?(gazeRay)
        default:
            pressed = nil
        }
    }

    // MARK: ترتيب النوافذ

    func face(_ node: SCNNode) {
        let d = node.simdWorldPosition - head.simdWorldPosition
        node.simdEulerAngles = simd_float3(0, atan2(-d.x, -d.z), 0)
    }

    private func place(_ node: SCNNode, distance: Float, y: Float, side: Float = 0) {
        var f = head.simdWorldFront
        f.y = 0
        f = simd_length(f) < 0.01 ? simd_float3(0, 0, -1) : simd_normalize(f)
        let right = simd_normalize(simd_cross(f, simd_float3(0, 1, 0)))
        node.simdPosition = head.simdWorldPosition + f * distance + right * side + simd_float3(0, y, 0)
        face(node)
    }

    func recenter() {
        needsRecenter = false
        if windows.isEmpty {
            place(menu, distance: 1.2, y: 0)
        } else {
            place(menu, distance: 1.1, y: -0.2, side: -1.0)
        }
        for (i, w) in windows.enumerated() {
            let side: Float = [0, 0.95, -0.95, 0.5][i % 4]
            place(w, distance: 1.4, y: i % 4 == 3 ? 0.75 : 0.1, side: side)
        }
        if keyboard.parent != nil { placeKeyboard() }
    }

    func add(_ window: FloatingWindow) {
        window.curved = curvedScreens
        window.layout()
        windows.append(window)
        scene.rootNode.addChildNode(window)
        recenter()
    }

    func didClose(_ window: FloatingWindow) {
        windows.removeAll { $0 === window }
        if keyboard.target === window { keyboard.removeFromParentNode() }
        if windows.isEmpty { place(menu, distance: 1.2, y: 0) }
    }

    func open(_ site: Site) {
        if let s = site.url, let url = URL(string: s) {
            add(BrowserWindow(url: url, host: view.viewForBrowsers(below: content), controller: self))
        } else {
            add(GalleryWindow(controller: self))
        }
    }

    func closeAll() {
        windows.forEach { $0.close() }
    }

    private func placeKeyboard() {
        place(keyboard, distance: 0.85, y: -0.5)
        keyboard.simdEulerAngles.x = -0.5
    }

    func toggleKeyboard(for window: BrowserWindow) {
        if keyboard.parent != nil, keyboard.target === window {
            keyboard.removeFromParentNode()
            return
        }
        keyboard.target = window
        scene.rootNode.addChildNode(keyboard)
        placeKeyboard()
    }

    /// يكتب كلامك في الحقل المحدد (اضغط على حقل البحث أولاً)
    func voiceInput(for window: BrowserWindow) {
        cursor.geometry?.firstMaterial?.diffuse.contents = UIColor.systemRed
        voice.listen { [weak window] text in window?.type(text) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.cursor.geometry?.firstMaterial?.diffuse.contents = UIColor.white
        }
    }
}

private extension UIView {
    /// حاوية خلف شاشة العرض توضع فيها صفحات الويب
    func viewForBrowsers(below top: UIView) -> UIView {
        if let v = viewWithTag(77) { return v }
        let v = UIView(frame: bounds)
        v.tag = 77
        v.isUserInteractionEnabled = false
        insertSubview(v, belowSubview: top)
        return v
    }
}
