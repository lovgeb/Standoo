import AppKit
import SwiftUI

enum DesignTokens {
    static let accentTeal = Color(red: 0.19, green: 0.72, blue: 0.69)
    static let accentMint = Color(red: 0.44, green: 0.89, blue: 0.78)
    static let accentIndigo = Color(red: 0.34, green: 0.44, blue: 0.88)
    static let accentAmber = Color(red: 0.94, green: 0.68, blue: 0.30)
    static let accentCoral = Color(red: 0.93, green: 0.44, blue: 0.40)

    static let softGradient = LinearGradient(
        colors: [accentTeal, accentMint],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static func scoreColor(for score: Int) -> Color {
        switch score {
        case 85...100: return accentMint
        case 70..<85: return accentTeal
        case 50..<70: return accentAmber
        default: return accentCoral
        }
    }
}

struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

struct GlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 14
    var paddingAmount: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .padding(paddingAmount)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.regularMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 14, padding: CGFloat = 14) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius, paddingAmount: padding))
    }
}
