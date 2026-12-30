import SwiftUI

/// Shared by the connection guide, settings and menu bar.
struct HopMark: View {
    var size: CGFloat = 38

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(LinearGradient(colors: [.cyan, .blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                Image(systemName: "macbook.and.iphone")
                    .font(.system(size: size * 0.49, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .strokeBorder(.white.opacity(0.22))
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct HopBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduced

    var body: some View {
        Color(nsColor: .windowBackgroundColor)
            .overlay {
                if !reduced {
                    LinearGradient(colors: [.indigo.opacity(0.13), .blue.opacity(0.07), .cyan.opacity(0.12)],
                                   startPoint: .leading, endPoint: .trailing)
                        .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .center))
                }
            }
            .ignoresSafeArea()
    }
}

struct SettingGroup<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 13)
            .background(.white.opacity(scheme == .dark ? 0.055 : 0.78), in: .rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.065)) }
    }
}

struct SettingLabel: View {
    let title: String
    let symbol: String
    let tint: Color

    init(_ title: String, _ symbol: String, _ tint: Color = .blue) {
        self.title = title
        self.symbol = symbol
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 25, height: 25)
                .foregroundStyle(.white)
                .background(tint.gradient, in: .rect(cornerRadius: 7))
                .accessibilityHidden(true)
            Text(title)
        }
    }
}

struct KeyCaps: View {
    let shortcut: Hotkey
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(shortcut.modifierLabel), id: \.self) { glyph in
                key(String(glyph))
            }
            key(Hotkey.names[shortcut.code] ?? "—")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shortcut.label)
    }

    private func key(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .padding(.horizontal, 6).frame(minWidth: 24, minHeight: 23)
            .background(.primary.opacity(0.07), in: .rect(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.11)) }
    }
}
