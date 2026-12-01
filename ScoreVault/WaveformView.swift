import SwiftUI

/// Draws the whole track as an RGB waveform in the style of Rekordbox: bars grow
/// from the bottom on a black background, coloured by the dominant frequencies
/// (red = bass, green = mids, blue = highs). The part already played is dimmed,
/// and clicking or dragging anywhere on it jumps to that point.
struct WaveformView: View {
    @Environment(\.theme) private var theme
    let points: [WavePoint]
    let progress: Double          // 0...1
    let isLoading: Bool
    let onSeek: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Canvas { context, size in
                    draw(into: &context, size: size)
                }

                if points.isEmpty {
                    if isLoading {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Analysing waveform…").font(.footnote).foregroundStyle(messageColor)
                        }
                    } else {
                        Text("No waveform available").font(.footnote).foregroundStyle(messageColor)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { value in
                    guard geo.size.width > 0 else { return }
                    onSeek(min(max(value.location.x / geo.size.width, 0), 1))
                }
            )
        }
        .frame(height: 110)
        .background(panelColor)
        .clipShape(RoundedRectangle(cornerRadius: corner))
        .overlay(RoundedRectangle(cornerRadius: corner).strokeBorder(borderColor, lineWidth: theme.waveStyle == .ink ? 1.5 : 1))
        .shadow(color: theme.waveStyle == .ink ? theme.text : .clear, radius: 0, x: 4, y: 4)
        .accessibilityLabel("Waveform. Drag to seek.")
    }

    private var corner: CGFloat {
        switch theme.waveStyle {
        case .rgb: return theme.isClassic ? 8 : 10
        case .lcd: return 0
        case .ink, .glass: return 4
        }
    }

    private var panelColor: Color { theme.wavePanel }

    private var borderColor: Color {
        switch theme.waveStyle {
        case .rgb: return theme.isClassic ? .clear : theme.panelBorder
        case .lcd: return theme.panelBorder
        case .ink: return theme.text
        case .glass: return Color(hex: 0x8E9096)
        }
    }

    private var messageColor: Color {
        theme.waveStyle == .rgb && theme.isClassic ? Color.white.opacity(0.7) : theme.textSecondary
    }

    private func draw(into context: inout GraphicsContext, size: CGSize) {
        guard !points.isEmpty, size.width >= 1 else { return }

        let count = points.count
        let columns = max(1, Int(size.width))            // one column per point of width
        let columnWidth = size.width / CGFloat(columns)
        let bottom = size.height - 2
        let maxHeight = size.height - 10                  // leaves room so nothing is cut off at the top
        let playedColumns = Int(Double(columns) * progress)

        for column in 0..<columns {
            // Several slices can share a column when the view is narrower than the data;
            // use the loudest of them so peaks stay visible.
            let start = min(column * count / columns, count - 1)
            let end = min(max(start + 1, (column + 1) * count / columns), count)
            var point = points[start]
            if end - start > 1 {
                for i in start..<end where points[i].amplitude > point.amplitude {
                    point = points[i]
                }
            }

            let height = max(1.5, CGFloat(point.amplitude) * maxHeight)
            // Quiet slices are a little darker, so loud parts stand out.
            let level = 0.55 + 0.45 * Double(point.amplitude)
            let dim = column < playedColumns ? 0.35 : 1.0
            let color: Color
            if let bands = theme.bands {
                // Blend the skin's low/mid/high colours by how strong each band is in this slice.
                let weights = [pow(Double(point.red), 1.6), pow(Double(point.green), 1.6), pow(Double(point.blue), 1.6)]
                let total = max(weights.reduce(0, +), 0.0001)
                var r = 0.0, g = 0.0, b = 0.0
                for (w, hex) in zip(weights, bands) {
                    r += w * Double((hex >> 16) & 0xFF) / 255
                    g += w * Double((hex >> 8) & 0xFF) / 255
                    b += w * Double(hex & 0xFF) / 255
                }
                let played = column < playedColumns ? 0.38 : 1.0
                color = Color(red: r / total, green: g / total, blue: b / total)
                    .opacity(played * (0.7 + 0.3 * Double(point.amplitude)))
            } else {
                color = Color(red: Double(point.red) * level * dim,
                              green: Double(point.green) * level * dim,
                              blue: Double(point.blue) * level * dim)
            }

            let rect = CGRect(x: CGFloat(column) * columnWidth, y: bottom - height,
                              width: columnWidth + 0.5, height: height)
            context.fill(Path(rect), with: .color(color))
        }

        let playheadX = size.width * CGFloat(progress)
        context.fill(Path(CGRect(x: playheadX - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(theme.waveStyle == .rgb ? .white : theme.text))
    }
}
