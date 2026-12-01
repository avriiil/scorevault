import SwiftUI

/// The Score Ring, small enough to sit in a toolbar.
struct ScoreRingMark: View {
    private static let colors: [Color] = [
        Color(hex: 0xE8484B), Color(hex: 0xEE8A4B), Color(hex: 0xF8E15A), Color(hex: 0x6EE47A),
        Color(hex: 0x3F86F0), Color(hex: 0x2F55E8), Color(hex: 0x8A3FF0),
    ]
    private static let cuts: [Double] = [0, 48, 90, 195, 240, 270, 326, 360]

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let width = size * 0.26
            ZStack {
                ForEach(0..<7, id: \.self) { i in
                    Circle()
                        .trim(from: Self.cuts[i] / 360, to: Self.cuts[i + 1] / 360)
                        .stroke(Self.colors[i], style: StrokeStyle(lineWidth: width))
                        .rotationEffect(.degrees(-90))
                }
            }
            .padding(width / 2)
            .frame(width: size, height: size)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Icon and name for the top right of the window: visible, but quiet.
struct BrandMark: View {
    var body: some View {
        HStack(spacing: 9) {
            ScoreRingMark()
                .frame(width: 27, height: 27)
            Text("SCOREVAULT")
                .font(.system(size: 16, weight: .heavy))
                .fontWidth(.condensed)
                .tracking(2.2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ScoreVault")
    }
}

/// Centre of the window toolbar, without the rounded frame the system draws around toolbar items.
struct BrandToolbar: ToolbarContent {
    var body: some ToolbarContent {
        if #available(macOS 26.0, iOS 26.0, *) {
            ToolbarItem(placement: .principal) { BrandMark() }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .principal) { BrandMark() }
        }
    }
}
