import UIKit

enum VREnvironment: CaseIterable {
    case room, cinema, beach, sunrise, hall, stars, lake

    var title: String {
        switch self {
        case .room: return "غرفتك"
        case .cinema: return "سينما مظلمة"
        case .beach: return "شاطئ"
        case .sunrise: return "شروق البحر"
        case .hall: return "صالة فخمة"
        case .stars: return "ليل النجوم"
        case .lake: return "بحيرة"
        }
    }
    var symbol: String {
        switch self {
        case .room: return "viewfinder"
        case .cinema: return "film"
        case .beach: return "beach.umbrella.fill"
        case .sunrise: return "sunrise.fill"
        case .hall: return "building.columns.fill"
        case .stars: return "moon.stars.fill"
        case .lake: return "water.waves"
        }
    }
    var color: UIColor {
        switch self {
        case .room, .cinema: return .darkGray
        case .beach: return .systemTeal
        case .sunrise: return .systemOrange
        case .hall: return .brown
        case .stars: return .systemIndigo
        case .lake: return .systemBlue
        }
    }

    /// nil = الكاميرا الحقيقية
    var background: Any? {
        switch self {
        case .room: return nil
        case .cinema: return UIColor(white: 0.015, alpha: 1)
        default:
            if let img = UIImage(named: "\(self).jpg") { return img }
            return panorama()
        }
    }

    private func panorama() -> UIImage {
        let size = CGSize(width: 2048, height: 1024)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).image { r in
            let ctx = r.cgContext
            func gradient(_ rect: CGRect, _ colors: [UIColor]) {
                let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                   colors: colors.map { $0.cgColor } as CFArray, locations: nil)!
                ctx.saveGState()
                ctx.clip(to: rect)
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: rect.minY),
                                       end: CGPoint(x: 0, y: rect.maxY), options: [])
                ctx.restoreGState()
            }
            func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor {
                UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1)
            }
            let sky = CGRect(x: 0, y: 0, width: 2048, height: 512)
            let ground = CGRect(x: 0, y: 512, width: 2048, height: 512)
            switch self {
            case .beach:
                gradient(sky, [rgb(60, 130, 210), rgb(200, 230, 250)])
                gradient(CGRect(x: 0, y: 512, width: 2048, height: 120), [rgb(30, 110, 150), rgb(110, 190, 190)])
                gradient(CGRect(x: 0, y: 632, width: 2048, height: 392), [rgb(225, 205, 160), rgb(170, 140, 100)])
            case .sunrise:
                gradient(sky, [rgb(70, 100, 160), rgb(255, 180, 110)])
                gradient(ground, [rgb(220, 140, 100), rgb(20, 40, 70)])
                rgb(255, 235, 180).setFill()
                ctx.fillEllipse(in: CGRect(x: 990, y: 440, width: 70, height: 70))
            case .stars:
                gradient(sky, [rgb(3, 5, 20), rgb(30, 40, 80)])
                gradient(ground, [rgb(20, 28, 55), rgb(2, 3, 10)])
                for _ in 0..<1400 {
                    UIColor(white: 1, alpha: CGFloat.random(in: 0.3...1)).setFill()
                    let s = CGFloat.random(in: 0.8...2.8)
                    ctx.fillEllipse(in: CGRect(x: CGFloat.random(in: 0...2048), y: CGFloat.random(in: 0...500), width: s, height: s))
                }
            case .lake:
                gradient(sky, [rgb(120, 160, 200), rgb(225, 230, 235)])
                gradient(ground, [rgb(150, 175, 190), rgb(35, 55, 70)])
                rgb(50, 75, 70).setFill()
                let hills = UIBezierPath()
                hills.move(to: CGPoint(x: 0, y: 512))
                for x in stride(from: 0, through: 2048, by: 64) {
                    let a = Double(x) / 2048 * 2 * Double.pi
                    hills.addLine(to: CGPoint(x: Double(x), y: 480 - 20 * sin(a * 5) - 12 * sin(a * 11)))
                }
                hills.addLine(to: CGPoint(x: 2048, y: 512))
                hills.fill()
            default: // الصالة
                gradient(sky, [rgb(245, 235, 210), rgb(190, 160, 120)])
                gradient(ground, [rgb(140, 90, 50), rgb(60, 35, 20)])
                for x in stride(from: 64, to: 2048, by: 256) {
                    gradient(CGRect(x: x, y: 250, width: 130, height: 262), [rgb(255, 250, 230), rgb(180, 210, 235)])
                    rgb(215, 190, 150).setFill()
                    ctx.fill(CGRect(x: x + 175, y: 150, width: 36, height: 400))
                }
            }
        }
    }
}
