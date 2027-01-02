import SwiftUI

private struct SuisuiLiquidGlassCapturePanelModifier: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: SuisuiRadius.card, style: .continuous)
        if #available(macOS 26.0, *) {
            content
                .padding(SuisuiSpacing.md)
                .background {
                    shape.fill(.clear)
                }
                .glassEffect(.regular, in: shape)
        } else {
            content
                .soloCard()
        }
    }
}

extension View {
    /// Glass for the capture panel, which floats over its surroundings. Cards
    /// with content to read stay on solid semantic surfaces.
    func suisuiLiquidGlassCapturePanel() -> some View {
        modifier(SuisuiLiquidGlassCapturePanelModifier())
    }
}
