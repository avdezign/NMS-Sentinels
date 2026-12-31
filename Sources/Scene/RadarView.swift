import SwiftUI

public struct RadarView: View {
    public let playerPos: GridPos
    public let sentinels: [SentinelEntity]
    public let debris: [DebrisEntity]
    public let pickups: [PickupEntity]
    public let viewportRect: CGRect
    public var onScoutPoint: ((CGFloat, CGFloat) -> Void)?

    private let radarSize: CGFloat = 152

    public init(
        playerPos: GridPos,
        sentinels: [SentinelEntity],
        debris: [DebrisEntity],
        pickups: [PickupEntity],
        viewportRect: CGRect,
        onScoutPoint: ((CGFloat, CGFloat) -> Void)? = nil
    ) {
        self.playerPos = playerPos
        self.sentinels = sentinels
        self.debris = debris
        self.pickups = pickups
        self.viewportRect = viewportRect
        self.onScoutPoint = onScoutPoint
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("50×50 SURFACE RADAR")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(red: 0.49, green: 0.83, blue: 0.99))
                Spacer()
                Text("\(sentinels.count)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(.red.opacity(0.95))
            }

            Canvas { context, size in
                let cols = CGFloat(GameState.boardCols)
                let rows = CGFloat(GameState.boardRows)
                let sx = size.width / cols
                let sy = size.height / rows

                // 5x5 tactical sector lines
                var gridPath = Path()
                for i in stride(from: 5, to: 50, by: 5) {
                    let x = CGFloat(i) * sx
                    let y = CGFloat(i) * sy
                    gridPath.move(to: CGPoint(x: x, y: 0))
                    gridPath.addLine(to: CGPoint(x: x, y: size.height))
                    gridPath.move(to: CGPoint(x: 0, y: y))
                    gridPath.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(gridPath, with: .color(Color.cyan.opacity(0.18)), lineWidth: 0.7)

                // Outer 50x50 perimeter border
                context.stroke(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .color(Color.orange.opacity(0.65)),
                    lineWidth: 1.2
                )

                // Debris Canisters (amber dots)
                for d in debris {
                    let r = CGRect(x: CGFloat(d.pos.x) * sx - 1.2, y: CGFloat(d.pos.y) * sy - 1.2, width: 2.6, height: 2.6)
                    context.fill(Path(r), with: .color(Color.orange))
                }

                // Pickups (royal-blue Deuterium plants, cyan EMP/Shield, green Suit Core)
                for pk in pickups {
                    let col: Color = {
                        switch pk.kind {
                        case .deuteriumPlant: return Color(red: 0.25, green: 0.62, blue: 1.0)
                        case .extraLife: return .green
                        case .shield, .emp: return .cyan
                        }
                    }()
                    let r = CGRect(x: CGFloat(pk.pos.x) * sx - 1.5, y: CGFloat(pk.pos.y) * sy - 1.5, width: 3.2, height: 3.2)
                    context.fill(Path(ellipseIn: r), with: .color(col))
                }

                // Sentinels (bright red dots)
                for s in sentinels {
                    let r = CGRect(x: (CGFloat(s.pos.x) + 0.5) * sx - 1.7, y: (CGFloat(s.pos.y) + 0.5) * sy - 1.7, width: 3.4, height: 3.4)
                    context.fill(Path(ellipseIn: r), with: .color(Color.red))
                }

                // Current zoomed viewport rectangle
                if viewportRect.width > 0 && viewportRect.height > 0 {
                    let vr = CGRect(
                        x: viewportRect.minX * sx,
                        y: viewportRect.minY * sy,
                        width: viewportRect.width * sx,
                        height: viewportRect.height * sy
                    )
                    context.fill(Path(vr), with: .color(Color.cyan.opacity(0.12)))
                    context.stroke(Path(vr), with: .color(Color.cyan.opacity(0.8)), lineWidth: 1.1)
                }

                // Hero dot
                let hr = CGRect(
                    x: (CGFloat(playerPos.x) + 0.5) * sx - 2.8,
                    y: (CGFloat(playerPos.y) + 0.5) * sy - 2.8,
                    width: 5.6,
                    height: 5.6
                )
                context.fill(Path(ellipseIn: hr), with: .color(.white))
                context.stroke(Path(ellipseIn: hr), with: .color(.cyan), lineWidth: 1.2)
            }
            .frame(width: radarSize, height: radarSize)
            .background(Color(red: 0.03, green: 0.05, blue: 0.10))
            .cornerRadius(4)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        let gx = max(0, min(CGFloat(GameState.boardCols), (val.location.x / radarSize) * CGFloat(GameState.boardCols)))
                        let gy = max(0, min(CGFloat(GameState.boardRows), (val.location.y / radarSize) * CGFloat(GameState.boardRows)))
                        onScoutPoint?(gx, gy)
                    }
            )
            .help("Click or drag on the radar to scout anywhere on the 50×50 map")
        }
        .padding(9)
        .frame(width: radarSize + 18)
        .background(Color(red: 0.04, green: 0.07, blue: 0.13).opacity(0.90))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.cyan.opacity(0.55), lineWidth: 1.2)
        )
        .cornerRadius(8)
        .shadow(color: .black.opacity(0.65), radius: 10, x: 0, y: 4)
    }
}
