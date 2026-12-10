#if os(Android)
import Foundation
#if canImport(Dispatch)
import Dispatch
#endif

/// Separable Lanczos-3 reduction for hosts without Core Image.
///
/// A phone preview is reduced twice: the RAW decoder delivers a working copy, then the editor
/// fits that copy to the viewport. The portable box filter is an exact area average, but two box
/// passes in sequence remove the passband detail that the Mac's Gaussian-prefiltered Lanczos path
/// keeps. This filter low-passes by the reduction ratio in one pass, so the second reduction no
/// longer compounds the first.
final class LanczosResampler: HostResampler {
    func reduce(_ rgba: [Float], width: Int, height: Int,
                to targetWidth: Int, _ targetHeight: Int) -> [Float]? {
        guard targetWidth > 0, targetHeight > 0,
              targetWidth <= width, targetHeight <= height,
              targetWidth != width || targetHeight != height,
              rgba.count >= width * height * 4 else { return nil }
        let columns = Self.taps(from: width, to: targetWidth)
        let rows = Self.taps(from: height, to: targetHeight)

        var horizontal = [Float](repeating: 0, count: targetWidth * height * 4)
        rgba.withUnsafeBufferPointer { source in
            horizontal.withUnsafeMutableBufferPointer { destination in
                let destination = destination
                Self.concurrent(height) { y in
                    let row = y * width
                    for x in 0..<targetWidth {
                        let tap = columns[x]
                        var sum = SIMD4<Float>(repeating: 0)
                        for (offset, weight) in tap.weights.enumerated() {
                            let i = (row + tap.first + offset) * 4
                            sum += SIMD4(source[i], source[i + 1], source[i + 2], source[i + 3])
                                * weight
                        }
                        let o = (y * targetWidth + x) * 4
                        destination[o] = max(0, sum.x)
                        destination[o + 1] = max(0, sum.y)
                        destination[o + 2] = max(0, sum.z)
                        destination[o + 3] = 1
                    }
                }
            }
        }

        var output = [Float](repeating: 0, count: targetWidth * targetHeight * 4)
        horizontal.withUnsafeBufferPointer { source in
            output.withUnsafeMutableBufferPointer { destination in
                let destination = destination
                Self.concurrent(targetHeight) { y in
                    let tap = rows[y]
                    for x in 0..<targetWidth {
                        var sum = SIMD4<Float>(repeating: 0)
                        for (offset, weight) in tap.weights.enumerated() {
                            let i = ((tap.first + offset) * targetWidth + x) * 4
                            sum += SIMD4(source[i], source[i + 1], source[i + 2], source[i + 3])
                                * weight
                        }
                        let o = (y * targetWidth + x) * 4
                        destination[o] = max(0, sum.x)
                        destination[o + 1] = max(0, sum.y)
                        destination[o + 2] = max(0, sum.z)
                        destination[o + 3] = 1
                    }
                }
            }
        }
        return output
    }

    /// One axis' source spans and normalized weights. Downsampling widens the kernel by the
    /// reduction ratio, which is what band-limits the result before decimation.
    private static func taps(from source: Int, to target: Int) -> [(first: Int, weights: [Float])] {
        let scale = Double(source) / Double(target)
        let filterScale = max(1, scale)
        let support = 3 * filterScale
        return (0..<target).map { index in
            let center = (Double(index) + 0.5) * scale - 0.5
            let first = max(0, Int((center - support).rounded(.up)))
            let last = min(source - 1, Int((center + support).rounded(.down)))
            var weights = [Float](repeating: 0, count: last - first + 1)
            var total = 0.0
            for i in first...last {
                let weight = lanczos((Double(i) - center) / filterScale)
                weights[i - first] = Float(weight)
                total += weight
            }
            if total != 0 {
                for i in weights.indices { weights[i] /= Float(total) }
            }
            return (first, weights)
        }
    }

    private static func sinc(_ x: Double) -> Double {
        if abs(x) < 1e-12 { return 1 }
        let p = Double.pi * x
        return sin(p) / p
    }

    private static func lanczos(_ x: Double) -> Double {
        abs(x) >= 3 ? 0 : sinc(x) * sinc(x / 3)
    }

    private static func concurrent(_ iterations: Int, _ body: @escaping (Int) -> Void) {
        #if canImport(Dispatch)
        DispatchQueue.concurrentPerform(iterations: iterations, execute: body)
        #else
        for index in 0..<iterations { body(index) }
        #endif
    }
}
#endif
