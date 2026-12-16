import AppKit
import Combine
import SwiftUI

/// A mirrored spectrum with low frequencies in the center. Core Animation
/// interpolates between audio buffers, so the app does no per-frame drawing.
struct SpectrumBarsView: NSViewRepresentable {
    let spectrumData: SpectrumData

    func makeNSView(context: Context) -> SpectrumBarsNSView {
        SpectrumBarsNSView(spectrumData: spectrumData)
    }

    func updateNSView(_ nsView: SpectrumBarsNSView, context: Context) {}
}

final class SpectrumBarsNSView: NSView {
    private static let barWidth: CGFloat = 2
    private static let barSpacing: CGFloat = 2
    private static let minimumBarHeight: CGFloat = 2
    /// Height limit of the outermost bars relative to the middle ones (0...1).
    private static let edgeDamping: CGFloat = 0.4
    private static let attackSeconds = 0.052
    private static let releaseSeconds = 0.175

    /// Colors for silent and full bars, as sRGB components so blending them is cheap.
    private static let quietColor = NSColor.systemBlue.usingColorSpace(.sRGB)!
    private static let loudColor = NSColor.systemPurple.usingColorSpace(.sRGB)!

    private let spectrumData: SpectrumData
    private let bars = (0..<(AudioSpectrumAnalyzer.bandCount * 2)).map { _ in CALayer() }
    private var subscription: AnyCancellable?

    init(spectrumData: SpectrumData) {
        self.spectrumData = spectrumData
        super.init(frame: .zero)

        wantsLayer = true
        for bar in bars {
            bar.cornerRadius = Self.barWidth / 2
            layer?.addSublayer(bar)
        }
        subscription = spectrumData.$magnitudes.removeDuplicates().sink { [weak self] levels in
            self?.updateBars(levels)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        let totalBarWidth = CGFloat(bars.count) * Self.barWidth
        let spacing = min(
            Self.barSpacing,
            max(1, (bounds.width - totalBarWidth) / CGFloat(bars.count - 1))
        )
        let contentWidth = totalBarWidth + CGFloat(bars.count - 1) * spacing
        let startX = max(0, (bounds.width - contentWidth) / 2)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            bar.position = CGPoint(
                x: startX + CGFloat(index) * (Self.barWidth + spacing) + Self.barWidth / 2,
                y: bounds.midY
            )
        }
        updateBars(spectrumData.magnitudes)
        CATransaction.commit()
    }

    private func updateBars(_ levels: [Float]?) {
        guard !bounds.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        if levels == nil { CATransaction.setDisableActions(true) }

        let center = bars.count / 2
        for band in 0..<center {
            let magnitude = levels?[band] ?? 0
            let right = center + band
            let height = max(
                Self.minimumBarHeight,
                CGFloat(magnitude) * bounds.height * Self.envelope(at: right, of: bars.count)
            )
            let color = Self.color(for: magnitude)
            let rising = height > bars[right].bounds.height
            CATransaction.setAnimationDuration(rising ? Self.attackSeconds : Self.releaseSeconds)
            for index in [center - 1 - band, right] {
                let bar = bars[index]
                if levels == nil { bar.removeAllAnimations() }
                bar.bounds = CGRect(x: 0, y: 0, width: Self.barWidth, height: height)
                bar.backgroundColor = color
            }
        }
        CATransaction.commit()
    }

    /// Blends from `quietColor` at 0 to `loudColor` at 1.
    private static func color(for magnitude: Float) -> CGColor {
        let amount = CGFloat(min(1, max(0, magnitude)))
        func blend(_ quiet: CGFloat, _ loud: CGFloat) -> CGFloat {
            quiet + (loud - quiet) * amount
        }
        return CGColor(
            srgbRed: blend(quietColor.redComponent, loudColor.redComponent),
            green: blend(quietColor.greenComponent, loudColor.greenComponent),
            blue: blend(quietColor.blueComponent, loudColor.blueComponent),
            alpha: 1
        )
    }

    /// Scales bar heights from 1 in the middle down to `edgeDamping` at the
    /// outer edges along a half-cosine, shaping the bars into a gentle dome.
    private static func envelope(at index: Int, of count: Int) -> CGFloat {
        let center = CGFloat(count - 1) / 2
        let distance = abs(CGFloat(index) - center) / center
        return edgeDamping + (1 - edgeDamping) * cos(distance * .pi / 2)
    }
}
