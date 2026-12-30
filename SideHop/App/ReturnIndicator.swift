import SwiftUI

/// Always visible while routing, independently of the optional switch HUD.
/// A panel on every screen keeps the escape route visible across Spaces.
@MainActor final class ReturnIndicator: ObservableObject {
    @Published private(set) var holding = false
    private var panels: [NSPanel] = []
    private var demo: Task<Void, Never>?

    func show(name: String, shortcut: Hotkey, preview: Bool = false) {
        hide()
        for screen in NSScreen.screens {
            let panel = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless],
                                backing: .buffered, defer: true, screen: screen)
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.backgroundColor = .clear
            panel.isOpaque = false
            let view = NSHostingView(rootView: ReturnBanner(indicator: self, name: name,
                                                             shortcut: shortcut, preview: preview))
            panel.contentView = view
            let frame = screen.visibleFrame
            let size = view.fittingSize
            panel.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height - 12,
                                  width: size.width, height: size.height).integral, display: true)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        if preview {
            demo = Task { [weak self] in
                do {
                    try await Task.sleep(for: .seconds(3))
                    self?.setHolding(true)
                    try await Task.sleep(for: InputRouter.escapeDelay)
                    self?.hide()
                } catch { return }
            }
        }
    }

    func setHolding(_ active: Bool) { holding = active }

    func hide() {
        demo?.cancel()
        demo = nil
        for panel in panels { panel.orderOut(nil) }
        panels.removeAll()
        holding = false
    }
}

private struct ReturnBanner: View {
    @ObservedObject var indicator: ReturnIndicator
    let name: String
    let shortcut: Hotkey
    let preview: Bool

    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "iphone").font(.system(size: 25, weight: .medium))
                VStack(alignment: .leading, spacing: 2) {
                    Text(preview ? "プレビュー" : "操作中")
                        .font(.caption.weight(.semibold)).foregroundStyle(.mint)
                    Text(name).font(.headline).lineLimit(1).frame(maxWidth: 132, alignment: .leading)
                }.fixedSize(horizontal: true, vertical: false)
            }
            Divider().frame(height: 36)
            HStack(spacing: 10) {
                Text("Esc").font(.system(size: 15, weight: .bold, design: .rounded))
                    .frame(width: 46, height: 36)
                    .background(.white.opacity(0.14))
                    .background(alignment: .leading) {
                        Rectangle().fill(.blue).scaleEffect(x: indicator.holding ? 1 : 0, anchor: .leading)
                            .animation(indicator.holding ? .linear(duration: 1) : nil, value: indicator.holding)
                    }
                    .clipShape(.rect(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.38)) }
                VStack(alignment: .leading, spacing: 4) {
                    Text("1秒長押しでMacに戻る").font(.headline)
                    Text("すぐに戻る  " + shortcut.label).font(.callout).foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .fixedSize()
        .padding(.horizontal, 21).padding(.vertical, 13)
        .glassEffect(.regular.tint(.black.opacity(0.62)), in: .rect(cornerRadius: 23))
        .environment(\.colorScheme, .dark)
    }
}
