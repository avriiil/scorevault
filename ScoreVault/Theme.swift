import Combine
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// The looks you can pick in the ⋯ menu or in Settings.
enum Skin: String, CaseIterable, Identifiable {
    case classic, deck97, booth, crate, brushed

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .classic: return "Classic"
        case .deck97: return "Deck 97"
        case .booth: return "PhDJ Booth"
        case .crate: return "Crate"
        case .brushed: return "Brushed Silver"
        }
    }

    var summary: String {
        switch self {
        case .classic: return "The standard system look."
        case .deck97: return "Retro metal with a green LCD."
        case .booth: return "Black stage, white rules and the seven colours of The Score."
        case .crate: return "Warm paper, serif type and ink."
        case .brushed: return "Early-2000s brushed aluminium, glossy gel buttons and a pale LCD."
        }
    }
}

/// All the colours and shapes a skin changes. Views read it from the environment.
struct Theme {
    enum ChipStyle { case system, bevel, square, outline, gel, score }
    enum WaveStyle { case rgb, lcd, ink, glass }
    enum ControlStyle { case system, bevel, flat, vinyl, gel }

    var skin: Skin
    var scheme: ColorScheme?          // nil = follow the system
    var background: Color
    var backgroundBottom: Color
    var listBackground: Color
    var wavePanel: Color
    var panel: Color
    var panelBorder: Color
    var text: Color
    var textSecondary: Color
    var highlight: Color              // selected chips, play marks
    var accentText: Color             // text on a highlighted chip
    var readout: Color                // BPM number
    var fieldText: Color              // text typed into fields
    /// Colours for low, mid and high frequencies in the waveform (nil = classic red/green/blue).
    var bands: [UInt32]?
    var chipStyle: ChipStyle
    var waveStyle: WaveStyle
    var controlStyle: ControlStyle
    var design: Font.Design
    var readoutDesign: Font.Design
    var rowTextOverride: Color? = nil
    var rowSecondaryOverride: Color? = nil
    var tintOverride: Color? = nil

    var rowText: Color { rowTextOverride ?? text }
    var rowSecondary: Color { rowSecondaryOverride ?? textSecondary }
    var tint: Color { tintOverride ?? highlight }

    var isClassic: Bool { skin == .classic }

    var legendColors: [Color] {
        (bands ?? [0xFF4A4A, 0x4AE05A, 0x4A8DFF]).map { Color(hex: $0) }
    }

    static func make(_ skin: Skin) -> Theme {
        switch skin {
        case .classic:
            return Theme(skin: .classic, scheme: nil, background: .clear, backgroundBottom: .clear,
                         listBackground: .clear, wavePanel: .black,
                         panel: Color.secondary.opacity(0.12), panelBorder: .clear,
                         text: .primary, textSecondary: .secondary, highlight: .accentColor,
                         accentText: .white, readout: .primary, fieldText: .primary, bands: nil,
                         chipStyle: .system, waveStyle: .rgb, controlStyle: .system,
                         design: .default, readoutDesign: .rounded)
        case .deck97:
            var t = Theme(skin: .deck97, scheme: .dark,
                          background: Color(hex: 0x3D4259), backgroundBottom: Color(hex: 0x2B2F44),
                          listBackground: .black, wavePanel: Color(hex: 0x050805),
                          panel: Color(hex: 0x050805), panelBorder: Color(hex: 0x5B6280),
                          text: Color(hex: 0xD5DBF0), textSecondary: Color(hex: 0x9AA2BE),
                          highlight: Color(hex: 0x1EE61E), accentText: .black,
                          readout: Color(hex: 0x1EE61E), fieldText: Color(hex: 0x1EE61E),
                          bands: [0xFFB400, 0x1EE61E, 0x29D8FF],
                          chipStyle: .bevel, waveStyle: .lcd, controlStyle: .bevel,
                          design: .monospaced, readoutDesign: .monospaced)
            t.rowTextOverride = Color(hex: 0x1EE61E)
            t.rowSecondaryOverride = Color(hex: 0x12A612)
            t.tintOverride = Color(hex: 0x2F3FA8)
            return t
        case .booth:
            var t = Theme(skin: .booth, scheme: .dark,
                          background: .black, backgroundBottom: .black,
                          listBackground: .black, wavePanel: Color(hex: 0x050506),
                          panel: Color(hex: 0x0B0B0D), panelBorder: Color.white.opacity(0.55),
                          text: .white, textSecondary: Color(hex: 0xC9CBD1),
                          highlight: .white, accentText: .black,
                          readout: .white, fieldText: .white,
                          // The Score's colours: red lows, yellow mids, blue highs.
                          bands: [0xE8484B, 0xF8E15A, 0x3F86F0],
                          chipStyle: .score, waveStyle: .rgb, controlStyle: .flat,
                          design: .default, readoutDesign: .default)
            t.tintOverride = Color(hex: 0xE8484B)
            return t
        case .crate:
            return Theme(skin: .crate, scheme: .light,
                         background: Color(hex: 0xEFE6D4), backgroundBottom: Color(hex: 0xEFE6D4),
                         listBackground: Color(hex: 0xEFE6D4), wavePanel: Color(hex: 0xF8F1E2),
                         panel: Color(hex: 0xF8F1E2), panelBorder: Color(hex: 0x2A2118),
                         text: Color(hex: 0x2A2118), textSecondary: Color(hex: 0x6B4F33),
                         highlight: Color(hex: 0xC8452D), accentText: Color(hex: 0xF8F1E2),
                         readout: Color(hex: 0xB83A24), fieldText: Color(hex: 0x2A2118),
                         bands: [0xC8452D, 0xC98A1B, 0x2A7F8E],
                         chipStyle: .outline, waveStyle: .ink, controlStyle: .vinyl,
                         design: .serif, readoutDesign: .monospaced)
        case .brushed:
            return Theme(skin: .brushed, scheme: .light,
                         background: Color(hex: 0xE9EAEC), backgroundBottom: Color(hex: 0xC4C6CB),
                         listBackground: .white, wavePanel: .white,
                         panel: Color(hex: 0xD6DDB5), panelBorder: Color(hex: 0x7F8666),
                         text: Color(hex: 0x1C1C1E), textSecondary: Color(hex: 0x5B5F68),
                         highlight: Color(hex: 0x3875D7), accentText: .white,
                         readout: Color(hex: 0x1F2A10), fieldText: Color(hex: 0x1F2A10),
                         bands: [0x2D6BDC, 0x2FAE4A, 0xF29A1B],
                         chipStyle: .gel, waveStyle: .glass, controlStyle: .gel,
                         design: .default, readoutDesign: .monospaced)
        }
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.make(.classic)
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// Remembers the chosen skin on this device.
@MainActor
final class ThemeStore: ObservableObject {
    @Published var skin: Skin {
        didSet { UserDefaults.standard.set(skin.rawValue, forKey: "skin") }
    }

    init() {
        skin = Skin(rawValue: UserDefaults.standard.string(forKey: "skin") ?? "") ?? .classic
    }

    var theme: Theme { Theme.make(skin) }
}

// MARK: - Shared drawing

/// A square, raised button face with straight light and dark edges (pressed = sunken).
struct BevelBackground: View {
    var face: Color = Color(hex: 0x555B73)
    var pressed = false

    var body: some View {
        let light = Color(hex: 0xB4BBD2)
        let dark = Color(hex: 0x14172A)
        ZStack {
            Rectangle().fill(face)
            BevelEdges(topLeft: pressed ? dark : light, bottomRight: pressed ? light : dark)
            Rectangle().strokeBorder(Color.black, lineWidth: 1)
        }
    }
}

/// One-pixel edges: one colour along the top and left, another along the bottom and right.
struct BevelEdges: View {
    var topLeft: Color
    var bottomRight: Color

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            context.fill(Path(CGRect(x: 1, y: 1, width: w - 2, height: 1)), with: .color(topLeft))
            context.fill(Path(CGRect(x: 1, y: 1, width: 1, height: h - 2)), with: .color(topLeft))
            context.fill(Path(CGRect(x: 1, y: h - 2, width: w - 2, height: 1)), with: .color(bottomRight))
            context.fill(Path(CGRect(x: w - 2, y: 1, width: 1, height: h - 2)), with: .color(bottomRight))
        }
    }
}

/// Ridged strip that fills a title bar either side of its text.
struct Ridges: View {
    var body: some View {
        VStack(spacing: 1) {
            ForEach(0..<3, id: \.self) { i in
                Rectangle().fill(i == 1 ? Color(hex: 0x1C1F30) : Color(hex: 0x9CA3BC)).frame(height: 1)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Window title bar for the Deck 97 skin.
struct DeckTitleBar: View {
    var title: String = "TAGTHIS"

    var body: some View {
        HStack(spacing: 8) {
            Ridges()
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .tracking(2)
                .foregroundStyle(Color(hex: 0xD5DBF0))
            Ridges()
        }
        .padding(.vertical, 3)
    }
}

struct SkinBackground: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        if theme.isClassic {
            content
        } else if theme.skin == .brushed {
            content.background(BrushedMetal().ignoresSafeArea())
        } else {
            content.background(
                LinearGradient(colors: [theme.background, theme.backgroundBottom],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            )
        }
    }
}

struct SkinListStyle: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        if theme.isClassic {
            content
        } else {
            content
                .scrollContentBackground(.hidden)
                .background(theme.listBackground)
                .fontDesign(theme.design)
        }
    }
}

/// The box behind the BPM number and text fields.
struct SkinFieldBackground: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        switch theme.skin {
        case .classic:
            content.background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.15)))
        case .deck97:
            content
                .background(Rectangle().fill(theme.panel))
                .overlay(BevelEdges(topLeft: Color(hex: 0x0A0C16), bottomRight: Color(hex: 0x8A90A8)).allowsHitTesting(false))
                .overlay(Rectangle().strokeBorder(Color.black, lineWidth: 1).allowsHitTesting(false))
        case .booth:
            content
                .background(Rectangle().fill(Color(hex: 0x050506)))
                .overlay(Rectangle().strokeBorder(theme.panelBorder, lineWidth: 1).allowsHitTesting(false))
        case .crate:
            content
                .background(RoundedRectangle(cornerRadius: 4).fill(theme.panel))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(theme.text, lineWidth: 1.5).allowsHitTesting(false))
        case .brushed:
            content
                .background(RoundedRectangle(cornerRadius: 10).fill(
                    LinearGradient(colors: [Color(hex: 0xE2E8C6), Color(hex: 0xCBD3A8)],
                                   startPoint: .top, endPoint: .bottom)))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.panelBorder, lineWidth: 1).allowsHitTesting(false))
        }
    }
}

/// A text field: the system style for Classic, a skinned box otherwise.
struct SkinTextField: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        if theme.isClassic {
            content.textFieldStyle(.roundedBorder)
        } else {
            content
                .textFieldStyle(.plain)
                .foregroundStyle(theme.fieldText)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .modifier(SkinFieldBackground())
        }
    }
}

/// Read-only text such as the Comments preview: a plain line for Classic, a boxed readout otherwise.
struct SkinReadout: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        if theme.isClassic {
            content
        } else {
            content
                .foregroundStyle(theme.skin == .deck97 ? theme.readout : theme.text)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(SkinFieldBackground())
        }
    }
}

struct SkinSmallButton: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        if theme.isClassic {
            content.buttonStyle(.bordered).controlSize(.small)
        } else {
            content.buttonStyle(SkinSmallButtonStyle())
        }
    }
}

struct SkinSmallButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SkinSmallButtonFace(configuration: configuration)
    }
}

private struct SkinSmallButtonFace: View {
    @Environment(\.theme) private var theme
    let configuration: ButtonStyleConfiguration

    var body: some View {
        configuration.label
            .font(font)
            .textCase(theme.skin == .booth ? .uppercase : nil)
            .fontWidth(theme.skin == .booth ? .condensed : nil)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(labelColor)
            .background { face }
            .opacity(configuration.isPressed ? 0.7 : 1)
    }

    private var font: Font {
        switch theme.skin {
        case .deck97: return .system(size: 11, weight: .bold, design: .monospaced)
        case .booth: return .system(size: 13, weight: .heavy)
        default: return .system(size: 13, weight: .medium)
        }
    }

    private var labelColor: Color {
        theme.text
    }

    @ViewBuilder
    private var face: some View {
        switch theme.skin {
        case .deck97:
            BevelBackground()
        case .booth:
            Rectangle().fill(Color.clear)
                .overlay(Rectangle().strokeBorder(Color.white.opacity(0.7), lineWidth: 1))
        case .crate:
            Capsule().strokeBorder(theme.text, lineWidth: 1.5)
        case .brushed:
            Gel(shape: Capsule(), top: Color(hex: 0xFDFDFD), bottom: Color(hex: 0xCFD1D6), border: Color(hex: 0x8E9096))
        case .classic:
            Capsule().fill(Color.secondary.opacity(0.15))
        }
    }
}

extension View {
    func skinBackground() -> some View { modifier(SkinBackground()) }
    func skinList() -> some View { modifier(SkinListStyle()) }
    func skinField() -> some View { modifier(SkinFieldBackground()) }
    func skinTextField() -> some View { modifier(SkinTextField()) }
    func skinReadout() -> some View { modifier(SkinReadout()) }
    func skinSmallButton() -> some View { modifier(SkinSmallButton()) }
}

// MARK: - Skinned pieces

struct SectionTitle: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        switch theme.skin {
        case .classic:
            Text(text).font(.headline)
        case .deck97:
            DeckTitleBar(title: text.uppercased())
        case .booth:
            // Heavy condensed capitals over a thin white rule, like the headings in The Score.
            VStack(alignment: .leading, spacing: 5) {
                Text(text.uppercased())
                    .font(.system(size: 18, weight: .black))
                    .fontWidth(.condensed)
                    .tracking(0.6)
                    .foregroundStyle(.white)
                Rectangle().fill(Color.white.opacity(0.85)).frame(height: 1)
            }
        case .crate:
            VStack(alignment: .leading, spacing: 4) {
                Text(text.uppercased())
                    .font(.system(size: 12, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(theme.textSecondary)
                Rectangle().fill(theme.text).frame(height: 1.5)
            }
        case .brushed:
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(hex: 0x2B2B2D))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(LinearGradient(colors: [Color(hex: 0xF4F5F7), Color(hex: 0xCDCFD4)],
                                           startPoint: .top, endPoint: .bottom))
                .overlay(Rectangle().strokeBorder(Color(hex: 0x8E9096), lineWidth: 1))
        }
    }
}

/// Previous / play-pause / next, drawn in the skin's style.
struct TransportControls: View {
    @Environment(\.theme) private var theme
    let isPlaying: Bool
    let onPrevious: () -> Void
    let onToggle: () -> Void
    let onNext: () -> Void

    private var isBevel: Bool { theme.controlStyle == .bevel }
    private var isGel: Bool { theme.controlStyle == .gel }
    private var glyph: String { isPlaying ? "pause.fill" : "play.fill" }

    var body: some View {
        HStack(spacing: isBevel ? 8 : 14) {
            skip("backward.fill", label: "Previous track", action: onPrevious)
            playButton
            skip("forward.fill", label: "Next track", action: onNext)
        }
        .buttonStyle(.plain)
    }

    private func skip(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: isBevel ? 22 : (isGel ? 18 : 28)))
                .foregroundStyle(isBevel ? Color(hex: 0x14172A) : theme.text)
                .frame(width: isBevel ? 56 : (isGel ? 46 : 44), height: isBevel ? 48 : (isGel ? 46 : 56))
                .background {
                    if isBevel { BevelBackground(face: Color(hex: 0x959BB3)) }
                    if isGel {
                        Gel(shape: Circle(), top: Color(hex: 0xFDFDFD), bottom: Color(hex: 0xCDCFD4), border: Color(hex: 0x8E9096))
                    }
                }
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private var playButton: some View {
        Button(action: onToggle) {
            playFace
        }
        .accessibilityLabel(isPlaying ? "Pause" : "Play")
    }

    @ViewBuilder
    private var playFace: some View {
        switch theme.controlStyle {
        case .system:
            Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(theme.text)
        case .bevel:
            Image(systemName: glyph)
                .font(.system(size: 28))
                .foregroundStyle(Color(hex: 0x14172A))
                .frame(width: 76, height: 62)
                .background(BevelBackground(face: Color(hex: 0x959BB3)))
        case .flat:
            ZStack {
                Circle().fill(theme.text)
                Image(systemName: glyph)
                    .font(.system(size: 30))
                    .foregroundStyle(theme.background)
            }
            .frame(width: 72, height: 72)
        case .gel:
            Image(systemName: glyph)
                .font(.system(size: 24))
                .foregroundStyle(Color(hex: 0x2B2B2D))
                .frame(width: 66, height: 66)
                .background(Gel(shape: Circle(), top: Color(hex: 0xFFFFFF), bottom: Color(hex: 0xC6C8CD), border: Color(hex: 0x7C7F86)))
        case .vinyl:
            ZStack {
                Circle().fill(Color(hex: 0x16110C))
                Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 5).padding(5)
                Circle().fill(theme.highlight).frame(width: 36, height: 36)
                Image(systemName: glyph)
                    .font(.system(size: 16))
                    .foregroundStyle(theme.panel)
            }
            .frame(width: 80, height: 80)
        }
    }
}

// MARK: - Brushed Silver pieces

/// Silvery gloss: a gradient face with a bright highlight over the top half.
struct Gel<S: InsettableShape>: View {
    let shape: S
    let top: Color
    let bottom: Color
    let border: Color

    var body: some View {
        shape
            .fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
            .overlay(
                shape.inset(by: 1.5)
                    .fill(LinearGradient(colors: [Color.white.opacity(0.7), Color.white.opacity(0)],
                                         startPoint: .top, endPoint: .center))
            )
            .overlay(shape.strokeBorder(border, lineWidth: 1))
    }
}

/// Fine horizontal grain over a silver gradient.
struct BrushedMetal: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0xE9EAEC), Color(hex: 0xC4C6CB)],
                           startPoint: .top, endPoint: .bottom)
            Canvas { context, size in
                var y: CGFloat = 0
                var i = 0
                while y < size.height {
                    let v = Double((i * 7919) % 100) / 100
                    context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)),
                                 with: .color(Color.black.opacity(0.012 + v * 0.03)))
                    y += 2
                    i += 1
                }
            }
        }
    }
}

/// Small key under the waveform: which colour means low, mid and high frequencies.
struct BandLegend: View {
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 10) {
            item("Low", theme.legendColors[0])
            item("Mid", theme.legendColors[1])
            item("High", theme.legendColors[2])
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Waveform colours: low, mid and high frequencies")
    }

    private func item(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(name)
        }
    }
}

/// Puts the Mac page title in a green LCD box on Deck 97 and leaves other skins alone.
struct DeckReadoutIfNeeded: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        if theme.skin == .deck97 {
            content
                .foregroundStyle(theme.readout)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(SkinFieldBackground())
        } else {
            content
        }
    }
}
