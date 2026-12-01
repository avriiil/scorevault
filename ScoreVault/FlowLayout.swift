import SwiftUI

/// Lays out buttons left to right and wraps them onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            usedWidth = max(usedWidth, x - spacing)
        }
        return CGSize(width: usedWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// A toggle button used for genres and tags, drawn in the current skin's style.
struct ChipButton: View {
    @Environment(\.theme) private var theme
    let title: String
    let isSelected: Bool
    var isGenre = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { label }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var label: some View {
        switch theme.chipStyle {
        case .system:
            Text(title)
                .font(.body.weight(isSelected ? .semibold : .regular))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(
                    Capsule().fill(isSelected ? Color.accentColor : Color.secondary.opacity(0.15))
                )
        case .bevel:
            HStack(spacing: 7) {
                // A small indicator light that is lit while the button is on.
                Rectangle()
                    .fill(isSelected ? theme.readout : Color(hex: 0x1A2A1A))
                    .frame(width: 6, height: 6)
                    .overlay(Rectangle().strokeBorder(Color.black, lineWidth: 1))
                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .foregroundStyle(isSelected ? theme.readout : theme.text)
            .background(BevelBackground(face: isSelected ? Color(hex: 0x262A3C) : Color(hex: 0x555B73),
                                        pressed: isSelected))
        case .square:
            Text(title)
                .font(.system(size: 15, weight: isSelected ? .semibold : .medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .foregroundStyle(isSelected ? theme.accentText : theme.text)
                .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? theme.highlight : theme.panel))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(isSelected ? theme.highlight : theme.panelBorder, lineWidth: 1))
        case .gel:
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .foregroundStyle(isSelected ? Color.white : Color(hex: 0x222222))
                .background(
                    isSelected
                        ? Gel(shape: Capsule(), top: Color(hex: 0x8DB8FA), bottom: Color(hex: 0x2C6FE0), border: Color(hex: 0x2556B0))
                        : Gel(shape: Capsule(), top: Color(hex: 0xFDFDFD), bottom: Color(hex: 0xD3D5DA), border: Color(hex: 0x8E9096))
                )
        case .score:
            ScoreChip(title: title, isSelected: isSelected, isGenre: isGenre)
        case .outline:
            Text(title)
                .font(.system(size: 16, weight: isSelected ? .bold : .medium, design: .serif))
                .padding(.horizontal, 15)
                .padding(.vertical, 9)
                .foregroundStyle(isSelected ? theme.panel : theme.text)
                .background(Capsule().fill(isSelected ? theme.text : Color.clear))
                .overlay(Capsule().strokeBorder(theme.text, lineWidth: 1.5))
        }
    }
}


// MARK: - PhDJ Booth chips

/// The Score's seven colours, used for the genre buttons 1 to 7.
enum ScoreColors {
    static let red = Color(hex: 0xE8484B)
    static let orange = Color(hex: 0xEE8A4B)
    static let yellow = Color(hex: 0xF8E15A)
    static let green = Color(hex: 0x6EE47A)
    static let lightBlue = Color(hex: 0x3F86F0)
    static let blue = Color(hex: 0x2F55E8)
    static let purple = Color(hex: 0x8A3FF0)

    /// Colour (or two colours, for a "+" genre) for a genre button, nil for other names.
    static func genre(_ name: String) -> (Color, Color?, darkText: Bool)? {
        switch name.trimmingCharacters(in: .whitespaces) {
        case "1": return (red, nil, true)
        case "1+": return (red, orange, true)
        case "2": return (orange, nil, true)
        case "2+": return (orange, yellow, true)
        case "3": return (yellow, nil, true)
        case "3+": return (yellow, green, true)
        case "4": return (green, nil, true)
        case "4+": return (green, lightBlue, true)
        case "5": return (lightBlue, nil, false)
        case "5+": return (lightBlue, blue, false)
        case "6": return (blue, nil, false)
        case "6+": return (blue, purple, false)
        case "7": return (purple, nil, false)
        default: return nil
        }
    }
}

/// The lower-right half of a rectangle, cut along the diagonal from top-right to bottom-left.
private struct LowerRightHalf: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

private struct ScoreChip: View {
    let title: String
    let isSelected: Bool
    let isGenre: Bool

    var body: some View {
        let colors = isGenre ? ScoreColors.genre(title) : nil
        Text(title.uppercased())
            .font(.system(size: 16, weight: .black))
            .fontWidth(.condensed)
            .tracking(0.5)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(minWidth: 46)
            .foregroundStyle(textColor(colors))
            .background { fill(colors) }
            .overlay(Rectangle().strokeBorder(Color.white.opacity(isSelected ? 0 : 0.4), lineWidth: 1))
    }

    private func textColor(_ colors: (Color, Color?, darkText: Bool)?) -> Color {
        if let colors { return isSelected ? (colors.darkText ? .black : .white) : .white }
        return isSelected ? .black : .white
    }

    @ViewBuilder
    private func fill(_ colors: (Color, Color?, darkText: Bool)?) -> some View {
        if let colors {
            ZStack {
                colors.0
                if let second = colors.1 { second.clipShape(LowerRightHalf()) }
            }
            .opacity(isSelected ? 1 : 0.32)
        } else {
            Rectangle().fill(isSelected ? Color.white : Color.clear)
        }
    }
}
