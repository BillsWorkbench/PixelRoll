import SwiftUI

private struct ToolbarTooltipAnchor {
    let text: String
    let bounds: Anchor<CGRect>
}

private struct ToolbarTooltipKey: PreferenceKey {
    static let defaultValue: ToolbarTooltipAnchor? = nil
    static func reduce(value: inout ToolbarTooltipAnchor?, nextValue: () -> ToolbarTooltipAnchor?) {
        if let next = nextValue() { value = next }
    }
}

private struct ToolbarTooltipModifier: ViewModifier {
    let text: String
    @State private var showing = false
    @State private var hoverTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .accessibilityHint(Text(text))
            .onHover { inside in
                hoverTask?.cancel()
                if inside {
                    hoverTask = Task { @MainActor in
                        do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                        guard !Task.isCancelled else { return }
                        showing = true
                    }
                } else { showing = false }
            }
            .anchorPreference(key: ToolbarTooltipKey.self, value: .bounds) { anchor in
                showing ? ToolbarTooltipAnchor(text: text, bounds: anchor) : nil
            }
            .onDisappear { hoverTask?.cancel(); showing = false }
    }
}

extension View {
    func toolbarTooltip(_ text: String) -> some View {
        modifier(ToolbarTooltipModifier(text: text))
    }

    // The header owns one tooltip layer, so labels stay inside the window and draw
    // over the workspace rather than being clipped by individual toolbar buttons.
    func toolbarTooltipHost() -> some View {
        overlayPreferenceValue(ToolbarTooltipKey.self) { tip in
            GeometryReader { geometry in
                if let tip {
                    let bounds = geometry[tip.bounds]
                    let width = min(300, max(120, geometry.size.width - 24))
                    let x = min(max(12, bounds.midX - width / 2), max(12, geometry.size.width - width - 12))
                    Text(tip.text)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .frame(width: width - 20, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(10)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
                        .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
                        .offset(x: x, y: bounds.maxY + 8)
                        .accessibilityHidden(true)
                }
            }.allowsHitTesting(false)
        }
    }
}
