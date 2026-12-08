import SceneKit
import UIKit

struct Site {
    let name: String
    let symbol: String
    let color: UIColor
    let url: String?   // nil = المعرض
}

let sites: [Site] = [
    Site(name: "يوتيوب", symbol: "play.rectangle.fill", color: .systemRed, url: "https://m.youtube.com"),
    Site(name: "إنستغرام", symbol: "camera.fill", color: .systemPink, url: "https://www.instagram.com"),
    Site(name: "تيك توك", symbol: "music.note", color: .black, url: "https://www.tiktok.com"),
    Site(name: "واتساب", symbol: "phone.fill", color: .systemGreen, url: "https://web.whatsapp.com"),
    Site(name: "ChatGPT", symbol: "bubble.left.fill", color: .darkGray, url: "https://chatgpt.com"),
    Site(name: "Gemini", symbol: "sparkles", color: .systemBlue, url: "https://gemini.google.com"),
    Site(name: "Claude", symbol: "asterisk", color: .systemOrange, url: "https://claude.ai"),
    Site(name: "المتصفح", symbol: "safari", color: .darkGray, url: "https://www.google.com"),
    Site(name: "المعرض", symbol: "photo", color: .darkGray, url: nil)
]

/// القائمة الرئيسية: المواقع / البيئات / الإعدادات
final class MainMenu: Panel {
    enum Tab { case apps, environments, settings }
    private var tab = Tab.apps
    private weak var controller: MainViewController?

    init(controller: MainViewController) {
        self.controller = controller
        super.init(meters: CGSize(width: 0.9, height: 0.675), canvas: CGSize(width: 800, height: 600))
        reload()
    }
    required init?(coder: NSCoder) { fatalError() }

    func reload() {
        guard let c = controller else { return }
        var spots: [Hotspot] = []
        let dark = UIColor(white: 0.15, alpha: 0.88)

        draw { _, _ in
            UIKitDraw.rounded(CGRect(x: 270, y: 10, width: 260, height: 80), 40, dark)
            let tabs: [(Tab, String)] = [(.settings, "slider.horizontal.3"),
                                         (.environments, "mountain.2.fill"),
                                         (.apps, "square.grid.2x2.fill")]
            for (i, t) in tabs.enumerated() {
                let r = CGRect(x: 280 + CGFloat(i) * 80, y: 15, width: 80, height: 70)
                if t.0 == tab { UIKitDraw.rounded(r, 35, UIColor(white: 1, alpha: 0.25)) }
                UIKitDraw.symbol(t.1, center: CGPoint(x: r.midX, y: r.midY), size: 28)
                spots.append(Hotspot(rect: r) { [weak self] in self?.tab = t.0; self?.reload() })
            }

            func circle(_ i: Int, _ name: String, _ symbol: String, _ color: UIColor,
                        selected: Bool, action: @escaping () -> Void) {
                let row = i / 5, col = i % 5
                let count = row == 0 ? 5 : 4
                let x = 400 + (CGFloat(col) - CGFloat(count - 1) / 2) * 140
                let y = 185 + CGFloat(row) * 160
                let r = CGRect(x: x - 52, y: y - 52, width: 104, height: 104)
                color.setFill()
                UIBezierPath(ovalIn: r).fill()
                if selected {
                    UIColor.white.setStroke()
                    let ring = UIBezierPath(ovalIn: r.insetBy(dx: 3, dy: 3))
                    ring.lineWidth = 6
                    ring.stroke()
                }
                UIKitDraw.symbol(symbol, center: CGPoint(x: x, y: y), size: 44)
                UIKitDraw.rounded(CGRect(x: x - 65, y: y + 58, width: 130, height: 32), 16, dark)
                UIKitDraw.text(name, in: CGRect(x: x - 65, y: y + 58, width: 130, height: 32), size: 20)
                spots.append(Hotspot(rect: r, action: action))
            }

            func button(_ title: String, _ r: CGRect, action: @escaping () -> Void) {
                UIKitDraw.rounded(r, r.height / 2, dark)
                UIKitDraw.text(title, in: r, size: 26)
                spots.append(Hotspot(rect: r, action: action))
            }

            switch tab {
            case .apps:
                for (i, s) in sites.enumerated() {
                    circle(i, s.name, s.symbol, s.color, selected: false) { [weak c] in c?.open(s) }
                }
                button("رتّب قدامي", CGRect(x: 180, y: 480, width: 210, height: 70)) { [weak c] in c?.recenter() }
                button("إغلاق الكل", CGRect(x: 410, y: 480, width: 210, height: 70)) { [weak c] in c?.closeAll() }
            case .environments:
                for (i, e) in VREnvironment.allCases.enumerated() {
                    circle(i, e.title, e.symbol, e.color, selected: c.environment == e) { [weak self, weak c] in
                        c?.environment = e
                        self?.reload()
                    }
                }
            case .settings:
                button(c.stereo ? "وضع النظارة: مفعّل" : "وضع النظارة: متوقف",
                       CGRect(x: 180, y: 130, width: 440, height: 75)) { [weak self, weak c] in
                    c?.stereo.toggle(); self?.reload() }
                button(c.gazeEnabled ? "التحديد بالنظر: مفعّل" : "التحديد بالنظر: متوقف",
                       CGRect(x: 180, y: 220, width: 440, height: 75)) { [weak self, weak c] in
                    c?.gazeEnabled.toggle(); self?.reload() }
                button(c.handEnabled ? "تتبع اليد: مفعّل" : "تتبع اليد: متوقف",
                       CGRect(x: 180, y: 310, width: 440, height: 75)) { [weak self, weak c] in
                    c?.handEnabled.toggle(); self?.reload() }
                button(c.curvedScreens ? "انحناء الشاشات: مفعّل" : "انحناء الشاشات: متوقف",
                       CGRect(x: 180, y: 400, width: 440, height: 75)) { [weak self, weak c] in
                    c?.curvedScreens.toggle(); self?.reload() }
                button("رتّب قدامي", CGRect(x: 295, y: 495, width: 210, height: 70)) { [weak c] in c?.recenter() }
            }
        }
        hotspots = spots
    }
}

/// لوحة مفاتيح عربية / إنجليزية
final class Keyboard: Panel {
    weak var target: BrowserWindow?
    private var arabic = true

    init() {
        super.init(meters: CGSize(width: 0.8, height: 0.35), canvas: CGSize(width: 960, height: 420))
        reload()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func reload() {
        let digits = "1234567890".map(String.init)
        let letters: [[String]] = arabic
            ? ["ضصثقفغعهخحج", "شسيبلاتنمكط", "ئءؤرىةوزظذد"].map { $0.map(String.init) }
            : ["qwertyuiop", "asdfghjkl", "zxcvbnm.@/"].map { $0.map(String.init) }
        var spots: [Hotspot] = []
        draw { _, size in
            UIKitDraw.rounded(CGRect(origin: .zero, size: size), 30, UIColor(white: 0.12, alpha: 0.92))
            func key(_ label: String, _ r: CGRect, _ action: @escaping () -> Void) {
                UIKitDraw.rounded(r.insetBy(dx: 4, dy: 4), 12, UIColor(white: 1, alpha: 0.14))
                UIKitDraw.text(label, in: r, size: 32)
                spots.append(Hotspot(rect: r, action: action))
            }
            for (row, keys) in ([digits] + letters).enumerated() {
                let w = 940 / CGFloat(keys.count)
                for (i, k) in keys.enumerated() {
                    // العربية تبدأ من اليمين
                    let col = (arabic && row > 0) ? keys.count - 1 - i : i
                    key(k, CGRect(x: 10 + CGFloat(col) * w, y: 10 + CGFloat(row) * 80, width: w, height: 80)) {
                        [weak self] in self?.target?.type(k) }
                }
            }
            key(arabic ? "EN" : "ع", CGRect(x: 10, y: 330, width: 130, height: 80)) { [weak self] in
                self?.arabic.toggle(); self?.reload() }
            key("مسافة", CGRect(x: 140, y: 330, width: 450, height: 80)) { [weak self] in self?.target?.type(" ") }
            key("⌫", CGRect(x: 590, y: 330, width: 120, height: 80)) { [weak self] in self?.target?.backspace() }
            key("⏎", CGRect(x: 710, y: 330, width: 120, height: 80)) { [weak self] in self?.target?.enter() }
            key("✕", CGRect(x: 830, y: 330, width: 120, height: 80)) { [weak self] in self?.removeFromParentNode() }
        }
        hotspots = spots
    }
}
