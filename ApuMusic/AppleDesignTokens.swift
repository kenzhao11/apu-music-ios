import SwiftUI
import UIKit

/// Apple Music redesign tokens — mirrors docs/apple-ui/阶段0_apple-ui.md and
/// the web frontend's apple-tokens.css. Android copies the names and values.
enum AppleTokens {
    // MARK: Ambient cover background
    enum Ambient {
        static let coverSize: CGFloat = 320
        static let sourceBlur: CGFloat = 14
        static let cssBlurEquivalent: CGFloat = 70
        static let saturate: CGFloat = 1.6
        static let brightness: CGFloat = 0.72
        static let crossfade: Double = 0.8
        static let rotateSlowSeconds: Double = 90
        static let listScrim: Double = 0.16
        static let fallback = Color(hex: 0x1C1C1E)
    }

    // MARK: Glass
    enum Glass {
        static let background = Color(red: 34 / 255, green: 34 / 255, blue: 38 / 255).opacity(0.74)
        static let blur: CGFloat = 30
        static let saturate: Double = 1.8
        static let border = Color.white.opacity(0.14)
        static let borderWidth: CGFloat = 0.5
        static let highlight = Color.white.opacity(0.18)
        static let shadow = Color.black.opacity(0.35)
        static let shadowRadius: CGFloat = 30
        static let shadowY: CGFloat = 8
        static let chip = Color.white.opacity(0.14)
        static let fallback = Color(red: 34 / 255, green: 34 / 255, blue: 38 / 255).opacity(0.96)
    }

    // MARK: Text
    enum Text {
        static let primary = Color(hex: 0xF5F5F7)
        static let secondary = Color.white.opacity(0.62)
        static let tertiary = Color.white.opacity(0.34)
    }

    // MARK: Type scale
    enum Typography {
        static let pageTitle: CGFloat = 34
        static let groupTitle: CGFloat = 22
        static let trackTitle: CGFloat = 16
        static let subtitle: CGFloat = 13
    }

    // MARK: Accent & shape
    enum Radius {
        static let coverSmall: CGFloat = 8
        static let cover: CGFloat = 10
        static let coverLarge: CGFloat = 12
        static let card: CGFloat = 16
        static let pill: CGFloat = 999
    }

    static let accent = Color(hex: 0xFF375F)
    static let accentSoft = Color(hex: 0xFF375F).opacity(0.16)
    static let coverRing = Color.white.opacity(0.08)

    // MARK: Motion
    enum Motion {
        static let spring = Animation.spring(response: 0.42, dampingFraction: 0.78)
        static let flow = Animation.easeOut(duration: 0.8)
        static let fastSpring = Animation.spring(response: 0.28, dampingFraction: 0.82)
    }
}

/// Glass surface. iOS 26+ uses the system Liquid Glass material when the
/// compiler has its API; iOS 16–25 simulates it with .ultraThinMaterial plus
/// the shared tint, border, top highlight and shadow values.
struct AppleGlassModifier: ViewModifier {
    var cornerRadius: CGFloat = AppleTokens.Radius.card
    var tint: Bool = true

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(AppleTokens.Glass.border, lineWidth: AppleTokens.Glass.borderWidth))
        } else {
            simulated(content)
        }
        #else
        simulated(content)
        #endif
    }

    @ViewBuilder
    private func simulated(_ content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        if tint {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(AppleTokens.Glass.background)
                        }
                    }
                    .overlay(alignment: .top) {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(colors: [AppleTokens.Glass.highlight, .clear], startPoint: .top, endPoint: .center),
                                lineWidth: 1
                            )
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(AppleTokens.Glass.border, lineWidth: AppleTokens.Glass.borderWidth)
                    }
                    .shadow(color: AppleTokens.Glass.shadow, radius: AppleTokens.Glass.shadowRadius, x: 0, y: AppleTokens.Glass.shadowY)
            }
    }
}

extension View {
    func appleGlass(cornerRadius: CGFloat = AppleTokens.Radius.card, tint: Bool = true) -> some View {
        modifier(AppleGlassModifier(cornerRadius: cornerRadius, tint: tint))
    }
}

/// Pill glass button used by 播放 / 随机播放 / FM pills.
struct ApplePillButtonStyle: ButtonStyle {
    var prominent: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .frame(minHeight: 40)
            .background {
                Capsule(style: .continuous)
                    .fill(prominent ? Color.white.opacity(0.22) : AppleTokens.Glass.chip)
                    .overlay(Capsule(style: .continuous).stroke(AppleTokens.Glass.border, lineWidth: 0.5))
            }
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(AppleTokens.Motion.fastSpring, value: configuration.isPressed)
    }
}

/// Round glass icon button (back, download, more, search, favorite).
struct AppleCircleGlassButtonStyle: ButtonStyle {
    var size: CGFloat = 40

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(AppleTokens.Glass.chip))
            .overlay(Circle().stroke(AppleTokens.Glass.border, lineWidth: 0.5))
            .shadow(color: AppleTokens.Glass.shadow.opacity(0.5), radius: 10, y: 4)
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(AppleTokens.Motion.fastSpring, value: configuration.isPressed)
    }
}
