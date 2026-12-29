import AVFoundation
import PalmwaveCore
import SwiftUI

/// Mirrored camera picture with the joints on top. Green joints are usable, red ones are ignored.
final class PreviewNSView: NSView {
    private let preview: AVCaptureVideoPreviewLayer
    private let bones = CAShapeLayer(), good = CAShapeLayer(), weak = CAShapeLayer()
    private static let chains: [[JointName]] = [
        [.wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip],
        [.wrist, .indexMCP, .indexPIP, .indexDIP, .indexTip],
        [.wrist, .middleMCP, .middlePIP, .middleDIP, .middleTip],
        [.wrist, .ringMCP, .ringPIP, .ringDIP, .ringTip],
        [.wrist, .littleMCP, .littlePIP, .littleDIP, .littleTip],
    ]

    init(session: AVCaptureSession) {
        preview = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        preview.videoGravity = .resizeAspect
        bones.strokeColor = NSColor.white.cgColor
        bones.fillColor = nil
        bones.lineWidth = 2
        good.fillColor = NSColor.systemGreen.cgColor
        weak.fillColor = NSColor.systemRed.cgColor
        for l in [preview, bones, good, weak] as [CALayer] { layer?.addSublayer(l) }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        for l in [preview, bones, good, weak] as [CALayer] { l.frame = bounds }
    }

    /// AVFoundation measures from the top, but this layer draws from the bottom, so Y is flipped.
    private func layerPoint(_ p: CGPoint) -> CGPoint {
        let q = preview.layerPointConverted(fromCaptureDevicePoint: Coordinates.toCaptureDevice(p))
        return CGPoint(x: q.x, y: bounds.height - q.y)
    }

    func show(_ frame: HandFrame?) {
        // The connection is replaced when the camera changes, so check the mirroring each time.
        if let c = preview.connection, c.isVideoMirroringSupported, !c.isVideoMirrored {
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = true
        }
        let goodPath = CGMutablePath(), weakPath = CGMutablePath(), bonePath = CGMutablePath()
        if let frame {
            for (name, j) in frame.joints where j.confidence > 0 {
                let p = layerPoint(j.point)
                (frame.reliable(name) != nil ? goodPath : weakPath)
                    .addEllipse(in: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10))
            }
            for chain in Self.chains {
                for (a, b) in zip(chain, chain.dropFirst()) {
                    guard let ja = frame.reliable(a), let jb = frame.reliable(b) else { continue }
                    bonePath.move(to: layerPoint(ja.point)); bonePath.addLine(to: layerPoint(jb.point))
                }
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bones.path = bonePath; good.path = goodPath; weak.path = weakPath
        CATransaction.commit()
    }
}

struct PreviewView: NSViewRepresentable {
    let model: AppModel
    func makeNSView(context: Context) -> PreviewNSView {
        let view = PreviewNSView(session: model.tracker.session)
        model.onFrame = { [weak view] in view?.show($0) }
        return view
    }
    func updateNSView(_ view: PreviewNSView, context: Context) {}
}
