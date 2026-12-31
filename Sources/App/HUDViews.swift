import SwiftUI

public struct EdgeThreatsOverlay: View {
    public let threats: [EdgeThreatIndicator]

    public var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let margin: CGFloat = 20

            ZStack {
                ForEach(threats) { threat in
                    // Convert SpriteKit angle (+Y up) to SwiftUI (+Y down)
                    let swiftAngle = -threat.angle
                    let dx = cos(swiftAngle)
                    let dy = sin(swiftAngle)
                    let tx = abs(dx) > 0.0001 ? ((dx > 0 ? w - margin : margin) - w * 0.5) / dx : 1e9
                    let ty = abs(dy) > 0.0001 ? ((dy > 0 ? h - margin : margin) - h * 0.5) / dy : 1e9
                    let t = min(abs(tx), abs(ty))
                    let ix = w * 0.5 + dx * t
                    let iy = h * 0.5 + dy * t

                    // Avoid overlapping bottom-right radar minimap
                    if !(ix > w - 195 && iy > h - 195) {
                        ChevronShape()
                            .fill(Color.red.opacity(threat.urgency * 0.92))
                            .frame(width: 14, height: 14)
                            .rotationEffect(.radians(swiftAngle))
                            .position(x: ix, y: iy)
                            .shadow(color: .red.opacity(0.7), radius: 4)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

private struct ChevronShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.maxX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.3, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

public struct AtlasDiamondBadge: View {
    public var body: some View {
        ZStack {
            DiamondShape()
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.95, green: 0.22, blue: 0.26), Color(red: 0.62, green: 0.08, blue: 0.14)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .frame(width: 18, height: 26)
                .overlay(DiamondShape().stroke(Color.red.opacity(0.8), lineWidth: 1))
                .shadow(color: .red.opacity(0.6), radius: 5)
            Circle()
                .fill(Color.white.opacity(0.85))
                .frame(width: 5, height: 5)
        }
    }
}

private struct DiamondShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        p.closeSubpath()
        return p
    }
}

public struct RulesHelpSheet: View {
    @Binding public var isPresented: Bool
    public var isFirstLaunch: Bool = false

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                AtlasDiamondBadge()
                VStack(alignment: .leading, spacing: 2) {
                    Text(isFirstLaunch ? "WELCOME TO NMS SENTINELS" : "NMS SENTINELS — FIELD GUIDE & CONTROLS")
                        .font(.system(size: 15, weight: .heavy, design: .monospaced))
                        .foregroundColor(.white)
                    Text("Turn-Based 50×50 Planetary Survival — Lure Sentinels Into Crashing!")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.cyan.opacity(0.9))
                }
                Spacer()
                if !isFirstLaunch {
                    Button("Close") { isPresented = false }
                        .keyboardShortcut(.cancelAction)
                }
            }
            Divider().background(Color.cyan.opacity(0.3))

            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    quickStepCard(
                        "1. MOVE TO LURE SENTINELS",
                        "Click any of the 8 lit cyan squares around your Spaceman (or use Arrow keys / QWEASDZXC / Numpad) to step 1 tile. Click your Spaceman (or press S / 5 / .) to wait 1 turn. Every time you act, all Sentinels step 1 tile straight toward you.",
                        Color.cyan
                    )
                    quickStepCard(
                        "2. CRASH THEM INTO DEBRIS CANISTERS",
                        "You cannot fight Sentinels directly—running into one kills you. Trick 2 or more Sentinels into stepping onto the same tile so they collide into smoking Debris Canisters, then lure others into the canisters! Clear every Sentinel to warp to the next alien planet.",
                        Color.orange
                    )
                    quickStepCard(
                        "3. SCOUT THE 50×50 MAP & USE YOUR GEAR",
                        "• Look Around Map: Drag anywhere on the planet (or click/drag the 50×50 Radar, or hold Shift + Arrows) to scout without moving your Spaceman! Press H or click Recenter to snap back.\n• Jetpack Jump (Space / T): Launches you to a random tile 2–15 squares away (max 3 at any time; drops to max 2 from Level 5+; landing on a Sentinel or Debris Canister is fatal!).\n• Glowing Blue Deuterium Plant: Harvest on the surface to recharge +1 Jetpack jump up to your level cap (Sentinels destroy them if they step on them first!).\n• EMP Blast (B / F): Clears all 8 adjacent tiles.  • Wait / Last Stand (L): Hold position.\n• Hybrid vs. Classic: Hybrid adds Exosuit Shields, EMP Cores, Extra Suit Cores & multi-crash bonuses; Classic is pure vintage Daleks.",
                        Color(red: 0.35, green: 0.65, blue: 1.0)
                    )
                }
            }

            HStack {
                Spacer()
                Button(action: { isPresented = false }) {
                    Text(isFirstLaunch ? "START MISSION  ▶" : "BACK TO MISSION")
                        .font(.system(size: 13, weight: .heavy, design: .monospaced))
                        .foregroundColor(.white)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 10)
                        .background(
                            LinearGradient(
                                colors: [Color(red: 0.02, green: 0.52, blue: 0.78), Color(red: 0.14, green: 0.39, blue: 0.92)],
                                startPoint: .leading, endPoint: .trailing
                            )
                        )
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.cyan.opacity(0.9), lineWidth: 1.2))
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                Spacer()
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 590, height: 500)
        .background(Color(red: 0.06, green: 0.09, blue: 0.16))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.cyan.opacity(0.65), lineWidth: 1.5))
        .cornerRadius(12)
        .foregroundColor(.white)
    }

    private func quickStepCard(_ title: String, _ text: String, _ accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .heavy, design: .monospaced))
                .foregroundColor(accent)
            Text(text)
                .font(.system(size: 12.2))
                .foregroundColor(.white.opacity(0.90))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(0.10))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(accent.opacity(0.32), lineWidth: 1))
        .cornerRadius(8)
    }
}
