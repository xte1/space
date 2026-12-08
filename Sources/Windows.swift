import SceneKit
import UIKit
import WebKit
import AVFoundation

/// نافذة: محتوى + شريط أزرار + مقبض تحريك + زاوية تكبير
class FloatingWindow: SCNNode {
    let screen: Panel
    let toolbar: Toolbar
    private let mover = Panel(meters: CGSize(width: 0.25, height: 0.03), canvas: CGSize(width: 250, height: 30))
    private let corner = Panel(meters: CGSize(width: 0.08, height: 0.08), canvas: CGSize(width: 80, height: 80))
    var curved = true
    private var meters: CGSize
    private var canvas: CGSize
    weak var controller: MainViewController?
    private var dragDistance: Float = 1.3
    private var startScale: Float = 1
    private var startLength: Float = 1

    init(meters: CGSize, canvas: CGSize, controller: MainViewController) {
        self.meters = meters
        self.canvas = canvas
        self.controller = controller
        screen = Panel(meters: meters, canvas: canvas, radius: 1.4)
        toolbar = Toolbar(items: [("xmark", {})])
        super.init()
        [screen, toolbar, mover, corner].forEach { addChildNode($0) }

        mover.draw { _, s in UIKitDraw.rounded(CGRect(x: 0, y: 9, width: s.width, height: 12), 6, .white) }
        corner.draw { _, _ in
            let p = UIBezierPath(arcCenter: CGPoint(x: 20, y: 20), radius: 45, startAngle: 0,
                                 endAngle: .pi / 2, clockwise: true)
            p.lineWidth = 10
            p.lineCapStyle = .round
            UIColor.white.setStroke()
            p.stroke()
        }

        mover.onDragBegan = { [weak self] ray in
            guard let self else { return }
            self.dragDistance = simd_distance(ray.origin, self.simdWorldPosition)
        }
        mover.onDrag = { [weak self] ray in
            guard let self, let c = self.controller else { return }
            let offset = Float(self.meters.height / 2 + 0.13) * self.simdScale.x
            self.simdWorldPosition = ray.origin + ray.dir * self.dragDistance + simd_float3(0, offset, 0)
            c.face(self)
        }
        corner.onDragBegan = { [weak self] ray in
            guard let self else { return }
            self.startScale = self.simdScale.x
            self.startLength = max(0.05, self.planeDistance(ray) ?? 0.5)
        }
        corner.onDrag = { [weak self] ray in
            guard let self, let d = self.planeDistance(ray) else { return }
            let s = min(3, max(0.4, self.startScale * d / self.startLength))
            self.simdScale = simd_float3(repeating: s)
        }
        layout()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func planeDistance(_ ray: Ray) -> Float? {
        let normal = simd_normalize(simd_act(simdWorldOrientation, simd_float3(0, 0, 1)))
        let denom = simd_dot(ray.dir, normal)
        if abs(denom) < 0.001 { return nil }
        let t = simd_dot(simdWorldPosition - ray.origin, normal) / denom
        return simd_distance(ray.origin + ray.dir * t, simdWorldPosition)
    }

    func layout() {
        let h = Float(meters.height / 2)
        screen.resize(meters: meters, canvas: canvas, radius: curved ? 1.4 : 0)
        toolbar.simdPosition = simd_float3(0, -h - 0.06, 0.03)
        mover.simdPosition = simd_float3(0, -h - 0.13, 0.03)
        let edge = curved ? Float(1.4 * (1 - cos(meters.width / 2 / 1.4))) : 0
        corner.simdPosition = simd_float3(Float(meters.width / 2), -h, edge + 0.01)
    }

    func setSize(meters: CGSize, canvas: CGSize) {
        self.meters = meters
        self.canvas = canvas
        layout()
    }

    func close() {
        removeFromParentNode()
        controller?.didClose(self)
    }
}

// MARK: - نافذة المتصفح

final class BrowserWindow: FloatingWindow, WKNavigationDelegate, WKUIDelegate {
    let web: WKWebView
    private var portrait = true
    private var busy = false

    init(url: URL, host: UIView, controller: MainViewController) {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 430, height: 800), configuration: cfg)
        super.init(meters: CGSize(width: 0.5, height: 0.93), canvas: CGSize(width: 430, height: 800),
                   controller: controller)
        web.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        web.navigationDelegate = self
        web.uiDelegate = self
        host.insertSubview(web, at: 0) // خلف الواجهة حتى يستمر WebKit بالرسم
        web.load(URLRequest(url: url))
        screen.contents = UIColor.white

        toolbar.removeFromParentNode()
        let bar = Toolbar(items: [
            ("xmark", { [weak self] in self?.close() }),
            ("chevron.left", { [weak self] in _ = self?.web.goBack() }),
            ("chevron.right", { [weak self] in _ = self?.web.goForward() }),
            ("arrow.clockwise", { [weak self] in self?.web.reload() }),
            ("rectangle.portrait.rotate", { [weak self] in self?.rotate() }),
            ("mic.fill", { [weak self] in
                guard let self else { return }
                self.controller?.voiceInput(for: self) }),
            ("keyboard", { [weak self] in
                guard let self else { return }
                self.controller?.toggleKeyboard(for: self) })
        ])
        bar.simdPosition = toolbar.simdPosition
        addChildNode(bar)
        self.bar = bar

        screen.onClick = { [weak self] p in self?.tap(p) }
        screen.onScroll = { [weak self] dx, dy, p in self?.scroll(dx, dy, at: p) }
    }
    required init?(coder: NSCoder) { fatalError() }
    private var bar: Toolbar?

    private func rotate() {
        portrait.toggle()
        let size = portrait ? CGSize(width: 430, height: 800) : CGSize(width: 960, height: 600)
        web.frame = CGRect(origin: .zero, size: size)
        setSize(meters: portrait ? CGSize(width: 0.5, height: 0.93) : CGSize(width: 1.1, height: 0.6875),
                canvas: size)
        bar?.simdPosition = toolbar.simdPosition
    }

    func refresh() {
        guard !busy else { return }
        busy = true
        let cfg = WKSnapshotConfiguration()
        cfg.afterScreenUpdates = false
        web.takeSnapshot(with: cfg) { [weak self] image, _ in
            if let image { self?.screen.contents = image }
            self?.busy = false
        }
    }

    private func js(_ s: String) { web.evaluateJavaScript(s, completionHandler: nil) }

    private func quoted(_ s: String) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: [s]),
              let j = String(data: d, encoding: .utf8) else { return "''" }
        return "(\(j))[0]"
    }

    private func tap(_ p: CGPoint) {
        js("""
        (function(){var e=document.elementFromPoint(\(p.x),\(p.y));if(!e)return;
        var f=e.closest('input,textarea,[contenteditable="true"]');
        if(f){f.focus();f.click();}else{e.click();}})()
        """)
    }

    private func scroll(_ dx: CGFloat, _ dy: CGFloat, at p: CGPoint) {
        js("""
        (function(){var e=document.elementFromPoint(\(p.x),\(p.y));
        while(e&&e!==document.body&&e!==document.documentElement){
          var s=getComputedStyle(e);
          if(e.scrollHeight>e.clientHeight+5&&/(auto|scroll)/.test(s.overflowY)){e.scrollBy(\(dx),\(dy));return;}
          e=e.parentElement;}
        window.scrollBy(\(dx),\(dy));})()
        """)
    }

    func type(_ s: String) { js("document.execCommand('insertText',false,\(quoted(s)))") }
    func backspace() { js("document.execCommand('delete')") }
    func enter() {
        js("""
        (function(){var e=document.activeElement;if(!e)return;
        var o={key:'Enter',code:'Enter',keyCode:13,which:13,bubbles:true,cancelable:true};
        var go=e.dispatchEvent(new KeyboardEvent('keydown',o));
        e.dispatchEvent(new KeyboardEvent('keyup',o));
        if(go&&e.form){e.form.requestSubmit();}})()
        """)
    }

    // الروابط التي تفتح نافذة جديدة تُفتح في نفس النافذة
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil { webView.load(action.request) }
        return nil
    }

    override func close() {
        web.stopLoading()
        web.removeFromSuperview()
        super.close()
    }
}

// MARK: - نافذة الصور والفيديو

final class MediaWindow: FloatingWindow {
    private var player: AVPlayer?
    private var rate: Float = 1
    private var observer: NSObjectProtocol?

    init(image: UIImage, controller: MainViewController) {
        let size = MediaWindow.fit(image.size)
        super.init(meters: size, canvas: CGSize(width: size.width * 800, height: size.height * 800),
                   controller: controller)
        screen.contents = image
        toolbar.removeFromParentNode()
        let bar = Toolbar(items: [("xmark", { [weak self] in self?.close() })])
        bar.simdPosition = toolbar.simdPosition
        addChildNode(bar)
    }

    init(item: AVPlayerItem, aspect: CGSize, controller: MainViewController) {
        let size = MediaWindow.fit(aspect)
        super.init(meters: size, canvas: CGSize(width: size.width * 800, height: size.height * 800),
                   controller: controller)
        let p = AVPlayer(playerItem: item)
        player = p
        screen.contents = p
        toolbar.removeFromParentNode()
        let bar = Toolbar(items: [
            ("xmark", { [weak self] in self?.close() }),
            ("gobackward.10", { [weak self] in self?.seek(-10) }),
            ("playpause.fill", { [weak self] in self?.toggle() }),
            ("goforward.10", { [weak self] in self?.seek(10) }),
            ("speedometer", { [weak self] in self?.speed() }),
            ("speaker.wave.2.fill", { [weak self] in self?.player?.isMuted.toggle() })
        ])
        bar.simdPosition = toolbar.simdPosition
        addChildNode(bar)
        observer = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak p] _ in
            p?.seek(to: .zero)
            p?.play()
        }
        p.play()
    }
    required init?(coder: NSCoder) { fatalError() }

    private static func fit(_ s: CGSize) -> CGSize {
        let a = s.height > 0 ? s.width / s.height : 16.0 / 9.0
        return a >= 1 ? CGSize(width: 1.1, height: 1.1 / a) : CGSize(width: 0.9 * a, height: 0.9)
    }
    private func toggle() {
        guard let p = player else { return }
        if p.timeControlStatus == .paused { p.playImmediately(atRate: rate) } else { p.pause() }
    }
    private func seek(_ s: Double) {
        guard let p = player else { return }
        p.seek(to: p.currentTime() + CMTime(seconds: s, preferredTimescale: 600))
    }
    private func speed() {
        rate = rate >= 2 ? 0.5 : rate + 0.5
        player?.playImmediately(atRate: rate)
    }
    override func close() {
        player?.pause()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        super.close()
    }
}
