import SwiftUI

/// Layered ambient backdrop for the Home (and reusable on similar warm surfaces).
///
/// Composition:
///   1. `MeshGradient` over 9 anchor points — warm cream tones with terracotta whispers
///      in the top corners. All colors stay in the brand's warm-tone family (no second
///      accent), per the one-accent design rule in CLAUDE.md.
///   2. Top radial glow — softens the title block and gives the camera CTA a halo.
///   3. Bottom-right counter glow — small, very low opacity, balances the composition
///      so the page doesn't visually top-load.
///   4. Soft edge vignette — pulls the eye toward content, mimics a cookbook page
///      lit by a warm overhead lamp.
///   5. Ambient drift — two interior mesh points slowly orbit over an 8s loop. Subtle
///      enough that you only notice it if you stare; gives the page a "breathing"
///      quality that matches the warmth of the food-app brand.
struct HomeBackground: View {
    /// Drives the ambient drift. Animated 0 → 1 over 8s, autoreversing forever.
    @State private var phase: CGFloat = 0

    var body: some View {
        ZStack {
            meshLayer
            topGlow
            counterGlow
            vignette
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 8).repeatForever(autoreverses: true)) {
                phase = 1
            }
        }
    }

    // MARK: - Layers

    /// 3×3 MeshGradient. The four corner points are pinned; the five interior points
    /// drift slightly via `phase` to give a slow-breathing organic feel.
    private var meshLayer: some View {
        MeshGradient(
            width: 3,
            height: 3,
            points: meshPoints,
            colors: meshColors
        )
    }

    /// Anchor points for the 3×3 mesh. Corners pinned; interior points drift with `phase`.
    /// Pulled into a computed property because the inline literal blew the type-checker
    /// budget on the call site.
    private var meshPoints: [SIMD2<Float>] {
        let p = Float(phase)
        return [
            SIMD2<Float>(0, 0),
            SIMD2<Float>(0.5 + 0.04 * p, 0),
            SIMD2<Float>(1, 0),

            SIMD2<Float>(0, 0.5 - 0.03 * p),
            SIMD2<Float>(0.5 - 0.05 * p, 0.55 + 0.04 * p),
            SIMD2<Float>(1, 0.5 + 0.03 * p),

            SIMD2<Float>(0, 1),
            SIMD2<Float>(0.5 + 0.04 * p, 1),
            SIMD2<Float>(1, 1)
        ]
    }

    /// 9 cell colors — warm cream tones with terracotta whispers in the top corners.
    private var meshColors: [Color] {
        [
            // Top row — warm white with terracotta whispers
            Color(hex: "FAF6EF"),
            Color(hex: "F8F0E5"),
            Color(hex: "FBE6D6"),

            // Mid row — cream, lit center, warm right
            Color(hex: "F4ECDB"),
            Color(hex: "FFFAF1"),
            Color(hex: "F2E5D3"),

            // Bottom row — deeper sandstone
            Color(hex: "F0E6D2"),
            Color(hex: "EDE2CC"),
            Color(hex: "F3E8D5")
        ]
    }

    /// Soft terracotta glow centered above the title. Slightly pulses with `phase`
    /// for a barely-perceptible warmth fluctuation.
    private var topGlow: some View {
        RadialGradient(
            colors: [
                AppColor.accent.opacity(0.22 + 0.04 * phase),
                AppColor.accent.opacity(0.10),
                AppColor.accent.opacity(0)
            ],
            center: .top,
            startRadius: 0,
            endRadius: 280
        )
        .frame(width: 540, height: 540)
        .offset(y: -100)
        .blur(radius: 18)
        .blendMode(.plusLighter)
        .allowsHitTesting(false)
    }

    /// Small counter-glow at the bottom-right edge — keeps the composition balanced
    /// so the eye doesn't anchor only on the top accent.
    private var counterGlow: some View {
        GeometryReader { geo in
            RadialGradient(
                colors: [
                    AppColor.accent.opacity(0.10),
                    AppColor.accent.opacity(0)
                ],
                center: .center,
                startRadius: 0,
                endRadius: 200
            )
            .frame(width: 380, height: 380)
            .position(
                x: geo.size.width - 40,
                y: geo.size.height * 0.72
            )
            .blur(radius: 22)
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
        }
    }

    /// Soft inner shadow that darkens the very edges. Pulls the eye toward content;
    /// mimics warm overhead lighting falling on a cookbook page.
    private var vignette: some View {
        RadialGradient(
            colors: [
                Color.clear,
                Color.clear,
                Color(hex: "8A6F4D").opacity(0.06),
                Color(hex: "5A4530").opacity(0.10)
            ],
            center: .center,
            startRadius: 200,
            endRadius: 520
        )
        .blendMode(.multiply)
        .allowsHitTesting(false)
    }
}

#Preview {
    HomeBackground()
        .frame(width: 393, height: 852)
}
