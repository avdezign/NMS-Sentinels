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

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                AtlasDiamondBadge()
                Text("NMS SENTINELS — FIELD GUIDE & CONTROLS")
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                Spacer()
                Button("Close") { isPresented = false }
                    .keyboardShortcut(.cancelAction)
            }
            Divider().background(Color.cyan.opacity(0.3))

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    guideSection("OBJECTIVE",
                        "Outmaneuver relentless Sentinel drones across a 50×50 alien planetary surface. Lure Sentinels into colliding with each other to form smoking Debris Canisters, or into existing canisters. Clear every Sentinel to warp to the next planet biome."
                    )
                    guideSection("HOW SENTINELS MOVE",
                        "Every time you take an action, all surviving Sentinels move 1 tile straight toward your Spaceman (orthogonally or diagonally). They never dodge each other or Debris Canisters."
                    )
                    guideSection("ACTIONS & GEAR",
                        "• Jetpack Jump (Space / T): Launches you to a random tile 2–15 squares away! Starts with 3 jumps per level. Landing directly on a Sentinel or Debris Canister kills you.\n• Deuterium-Rich Plant (Glowing Blue): Harvest on the surface to gain +1 Jetpack jump (Sentinels destroy them if they step on them first!).\n• EMP Blast (B / F): Fires a 3×3 shockwave destroying all adjacent Sentinels.\n• Wait / Last Stand (L): Hybrid waits safely until a Sentinel is 1 tile away; Classic commits to Last Stand.\n• Exosuit Shield (Hybrid): Automatically deflects a Sentinel that steps onto you."
                    )
                    guideSection("CONTROLS",
                        "• Mouse: Click any of the 8 illuminated squares around the Spaceman (or further in that direction) to step. Click your Spaceman to wait 1 turn.\n• Keyboard: Arrow keys, Q/W/E/A/D/Z/X/C, or Numpad 1–9 (S / 5 / . = Wait 1 turn).\n• Zoom: Use the top Zoom slider or press + / - keys."
                    )
                    guideSection("HYBRID VS. CLASSIC MODE",
                        "• Hybrid: On-board pickups (Exosuit Shield, EMP Core, Extra Suit Core) that Sentinels destroy if they reach them first; EMP leaves Debris Canisters; multi-crash bonus scoring (3 pts for 2-crash, 5 pts for 3+ crash, plus level bonus).\n• Classic: Pure vintage Daleks—no pickups, 1 EMP per level, Last Stand, 1 pt per Sentinel."
                    )
                }
            }
        }
        .padding(20)
        .frame(width: 560, height: 470)
        .background(Color(red: 0.06, green: 0.09, blue: 0.16))
        .foregroundColor(.white)
    }

    private func guideSection(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(.cyan)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundColor(.white.opacity(0.88))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
