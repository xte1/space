import SceneKit
import UIKit

/// منطقة قابلة للضغط داخل لوحة (بإحداثيات اللوحة بالنقاط)
struct Hotspot {
    let rect: CGRect
    let action: () -> Void
}

/// لوحة ثلاثية الأبعاد (مسطحة أو منحنية)
class Panel: SCNNode {
    private(set) var meters: CGSize = .zero
    private(set) var canvas: CGSize = .zero
    private var radius: CGFloat = 0
    var hotspots: [Hotspot] = []
    var onClick: ((CGPoint) -> Void)?
    var onDragBegan: ((Ray) -> Void)?
    var onDrag: ((Ray) -> Void)?
    var onScroll: ((CGFloat, CGFloat, CGPoint) -> Void)?

    init(meters: CGSize, canvas: CGSize, radius: CGFloat = 0) {
        super.init()
        resize(meters: meters, canvas: canvas, radius: radius)
    }
    required init?(coder: NSCoder) { fatalError() }

    func resize(meters: CGSize, canvas: CGSize, radius: CGFloat) {
        self.meters = meters
        self.canvas = canvas
        self.radius = radius
        let old = geometry?.firstMaterial
        let g = Panel.mesh(size: meters, radius: radius)
        let m = old ?? SCNMaterial()
        m.lightingModel = .constant
        m.isDoubleSided = true
        m.blendMode = .alpha
        g.materials = [m]
        geometry = g
    }

    var contents: Any? {
        get { geometry?.firstMaterial?.diffuse.contents }
        set { geometry?.firstMaterial?.diffuse.contents = newValue }
    }

    func draw(_ block: (CGContext, CGSize) -> Void) {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 2
        f.opaque = false
        let r = UIGraphicsImageRenderer(size: canvas, format: f)
        contents = r.image { block($0.cgContext, canvas) }
    }

    func point(fromUV uv: CGPoint) -> CGPoint {
        CGPoint(x: uv.x * canvas.width, y: uv.y * canvas.height)
    }

    func click(at p: CGPoint) {
        if let h = hotspots.first(where: { $0.rect.contains(p) }) { h.action() }
        else { onClick?(p) }
    }

    static func mesh(size: CGSize, radius: CGFloat) -> SCNGeometry {
        let steps = radius > 0 ? 32 : 1
        var v: [SCNVector3] = []
        var t: [CGPoint] = []
        var idx: [Int32] = []
        for i in 0...steps {
            let u = CGFloat(i) / CGFloat(steps)
            var x = (u - 0.5) * size.width
            var z: CGFloat = 0
            if radius > 0 {
                let a = x / radius
                x = radius * sin(a)
                z = radius * (1 - cos(a))
            }
            v.append(SCNVector3(Float(x), Float(size.height / 2), Float(z)))
            t.append(CGPoint(x: u, y: 0))
            v.append(SCNVector3(Float(x), Float(-size.height / 2), Float(z)))
            t.append(CGPoint(x: u, y: 1))
        }
        for i in 0..<steps {
            let a = Int32(i * 2)
            idx += [a, a + 1, a + 2, a + 2, a + 1, a + 3]
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: v),
                                     SCNGeometrySource(textureCoordinates: t)],
                           elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
    }
}

struct Ray {
    var origin: simd_float3
    var dir: simd_float3
}

enum UIKitDraw {
    static func rounded(_ r: CGRect, _ radius: CGFloat, _ color: UIColor) {
        color.setFill()
        UIBezierPath(roundedRect: r, cornerRadius: radius).fill()
    }
    static func text(_ s: String, in r: CGRect, size: CGFloat, color: UIColor = .white, bold: Bool = false) {
        let p = NSMutableParagraphStyle()
        p.alignment = .center
        p.lineBreakMode = .byTruncatingTail
        let font = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .medium)
        let box = CGRect(x: r.minX, y: r.midY - font.lineHeight / 2, width: r.width, height: font.lineHeight)
        (s as NSString).draw(in: box, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
    }
    static func symbol(_ name: String, center: CGPoint, size: CGFloat, color: UIColor = .white) {
        let cfg = UIImage.SymbolConfiguration(pointSize: size, weight: .semibold)
        guard let img = UIImage(systemName: name, withConfiguration: cfg)?
            .withTintColor(color, renderingMode: .alwaysOriginal) else { return }
        img.draw(at: CGPoint(x: center.x - img.size.width / 2, y: center.y - img.size.height / 2))
    }
}

/// شريط أزرار أفقي
final class Toolbar: Panel {
    init(items: [(String, () -> Void)]) {
        let w = CGFloat(items.count) * 70 + 20
        super.init(meters: CGSize(width: w / 1000, height: 0.08), canvas: CGSize(width: w, height: 80))
        set(items)
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ items: [(String, () -> Void)]) {
        hotspots = items.enumerated().map { i, item in
            Hotspot(rect: CGRect(x: 10 + CGFloat(i) * 70, y: 5, width: 70, height: 70), action: item.1)
        }
        draw { _, size in
            UIKitDraw.rounded(CGRect(origin: .zero, size: size), 40, UIColor(white: 0.15, alpha: 0.85))
            for (i, item) in items.enumerated() {
                UIKitDraw.symbol(item.0, center: CGPoint(x: 45 + CGFloat(i) * 70, y: 40), size: 28)
            }
        }
    }
}
