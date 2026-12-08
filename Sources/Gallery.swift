import SceneKit
import UIKit
import Photos
import AVFoundation

final class GalleryWindow: FloatingWindow {
    private var assets: [PHAsset] = []
    private var thumbs: [String: UIImage] = [:]
    private var page = 0
    private var filter: PHAssetMediaType?
    private let perPage = 15

    init(controller: MainViewController) {
        super.init(meters: CGSize(width: 1.1, height: 0.715), canvas: CGSize(width: 1000, height: 650),
                   controller: controller)
        toolbar.removeFromParentNode()
        let bar = Toolbar(items: [
            ("xmark", { [weak self] in self?.close() }),
            ("chevron.left", { [weak self] in self?.turn(-1) }),
            ("chevron.right", { [weak self] in self?.turn(1) })
        ])
        bar.simdPosition = toolbar.simdPosition
        addChildNode(bar)
        redraw()
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] _ in
            DispatchQueue.main.async { self?.load() }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func load() {
        let o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        o.fetchLimit = 600
        let result = filter.map { PHAsset.fetchAssets(with: $0, options: o) } ?? PHAsset.fetchAssets(with: o)
        assets = result.objects(at: IndexSet(integersIn: 0..<result.count))
        page = 0
        loadThumbs()
    }

    private func turn(_ d: Int) {
        let last = max(0, (assets.count - 1) / perPage)
        page = min(last, max(0, page + d))
        loadThumbs()
    }

    private var visible: ArraySlice<PHAsset> {
        let start = min(page * perPage, assets.count)
        return assets[start..<min(start + perPage, assets.count)]
    }

    private func loadThumbs() {
        redraw()
        let o = PHImageRequestOptions()
        o.isNetworkAccessAllowed = true
        for a in visible where thumbs[a.localIdentifier] == nil {
            PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: 360, height: 300),
                                                  contentMode: .aspectFill, options: o) { [weak self] img, _ in
                guard let img else { return }
                DispatchQueue.main.async {
                    self?.thumbs[a.localIdentifier] = img
                    self?.redraw()
                }
            }
        }
    }

    private func redraw() {
        var spots: [Hotspot] = []
        screen.draw { ctx, size in
            UIKitDraw.rounded(CGRect(origin: .zero, size: size), 30, UIColor(white: 0.07, alpha: 0.96))
            UIKitDraw.text("المعرض", in: CGRect(x: 820, y: 20, width: 160, height: 50), size: 34, bold: true)
            let filters: [(String, PHAssetMediaType?)] = [("الكل", nil), ("فيديوهات", .video), ("صور", .image)]
            for (i, f) in filters.enumerated() {
                let r = CGRect(x: 30 + CGFloat(i) * 170, y: 20, width: 160, height: 55)
                UIKitDraw.rounded(r, 27, UIColor(white: 1, alpha: filter == f.1 ? 0.35 : 0.12))
                UIKitDraw.text(f.0, in: r, size: 24)
                spots.append(Hotspot(rect: r) { [weak self] in self?.filter = f.1; self?.load() })
            }
            for (i, a) in visible.enumerated() {
                let r = CGRect(x: 25 + CGFloat(i % 5) * 192, y: 100 + CGFloat(i / 5) * 180, width: 182, height: 170)
                UIKitDraw.rounded(r, 14, UIColor(white: 0.18, alpha: 1))
                if let t = thumbs[a.localIdentifier] {
                    ctx.saveGState()
                    UIBezierPath(roundedRect: r, cornerRadius: 14).addClip()
                    let s = max(r.width / t.size.width, r.height / t.size.height)
                    let w = t.size.width * s, h = t.size.height * s
                    t.draw(in: CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h))
                    ctx.restoreGState()
                }
                if a.mediaType == .video {
                    UIKitDraw.symbol("play.circle.fill", center: CGPoint(x: r.midX, y: r.midY), size: 40)
                }
                spots.append(Hotspot(rect: r) { [weak self] in self?.open(a) })
            }
        }
        screen.hotspots = spots
    }

    private func open(_ a: PHAsset) {
        if a.mediaType == .video {
            let o = PHVideoRequestOptions()
            o.isNetworkAccessAllowed = true
            PHImageManager.default().requestPlayerItem(forVideo: a, options: o) { [weak self] item, _ in
                guard let item else { return }
                DispatchQueue.main.async {
                    guard let c = self?.controller else { return }
                    c.add(MediaWindow(item: item,
                                      aspect: CGSize(width: a.pixelWidth, height: a.pixelHeight),
                                      controller: c))
                }
            }
        } else {
            let o = PHImageRequestOptions()
            o.isNetworkAccessAllowed = true
            o.deliveryMode = .highQualityFormat
            PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: 2048, height: 2048),
                                                  contentMode: .aspectFit, options: o) { [weak self] img, _ in
                guard let img else { return }
                DispatchQueue.main.async {
                    guard let c = self?.controller else { return }
                    c.add(MediaWindow(image: img, controller: c))
                }
            }
        }
    }
}
