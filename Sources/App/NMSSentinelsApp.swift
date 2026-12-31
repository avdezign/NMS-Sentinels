import SwiftUI
import SpriteKit
import AppKit

public final class GameController: ObservableObject, PlanetSceneDelegate {
    public let state: GameState
    public let scene: PlanetScene

    @Published public var mode: GameMode = .hybrid
    @Published public var level: Int = 1
    @Published public var score: Int = 0
    @Published public var highScore: Int = 0
    @Published public var sentinelsRemaining: Int = 0
    @Published public var jetpackCharges: Int = 3
    @Published public var maxJetpackCharges: Int = 3
    @Published public var empCharges: Int = 1
    @Published public var shieldCharges: Int = 0
    @Published public var extraLives: Int = 0
    @Published public var playerPos: GridPos = GridPos(25, 25)
    @Published public var playerFacing: Direction8 = .se
    @Published public var sectorLabel: String = "F6"
    @Published public var planetName: String = "Aetheris IV"
    @Published public var biomeTitle: String = "Atlas Volcanic Basalt"
    @Published public var isGameOver: Bool = false
    @Published public var isLevelComplete: Bool = false
    @Published public var isFreeLooking: Bool = false
    @Published public var deathReason: String? = nil

    @Published public var sentinelsSnapshot: [SentinelEntity] = []
    @Published public var debrisSnapshot: [DebrisEntity] = []
    @Published public var pickupsSnapshot: [PickupEntity] = []
    @Published public var viewportGridRect: CGRect = .zero
    @Published public var edgeThreats: [EdgeThreatIndicator] = []

    @Published public var zoomPixels: Double = 48.0 {
        didSet { scene.zoomTilePixels = CGFloat(zoomPixels) }
    }
    @Published public var gridOpacityPct: Double = 32.0 {
        didSet { scene.gridOpacity = CGFloat(gridOpacityPct / 100.0) }
    }
    @Published public var showScannerCones: Bool = true {
        didSet { scene.showScannerCones = showScannerCones }
    }
    @Published public var showEdgeThreats: Bool = true {
        didSet { scene.showEdgeThreats = showEdgeThreats }
    }
    @Published public var isMuted: Bool = false {
        didSet { SoundEngine.shared.isMuted = isMuted }
    }

    @Published public var toastMessage: String? = nil
    @Published public var toastIsWarning: Bool = false
    private var toastWorkItem: DispatchWorkItem?

    public init() {
        let gs = GameState(mode: .hybrid, persistHighScores: true)
        self.state = gs
        self.scene = PlanetScene(gameState: gs)
        self.scene.gameDelegate = self
        syncFromState()
    }

    public func syncFromState() {
        mode = state.mode
        level = state.level
        score = state.score
        highScore = state.currentHighScore
        sentinelsRemaining = state.sentinels.count
        jetpackCharges = state.jetpackCharges
        maxJetpackCharges = state.maxJetpackCharges
        empCharges = state.empCharges
        shieldCharges = state.shieldCharges
        extraLives = state.extraLives
        playerPos = state.playerPos
        playerFacing = state.playerFacing
        sectorLabel = state.sectorLabel
        let b = BiomeCatalog.biome(forLevel: state.level)
        planetName = b.planetName
        biomeTitle = b.biomeTitle
        isGameOver = state.isGameOver
        isLevelComplete = state.isLevelComplete
        isFreeLooking = scene.isFreeLooking
        deathReason = state.lastDeathReason
        sentinelsSnapshot = state.sentinels
        debrisSnapshot = state.debris
        pickupsSnapshot = state.pickups
        zoomPixels = Double(scene.zoomTilePixels)
    }

    public func switchMode(to newMode: GameMode) {
        guard newMode != state.mode else { return }
        scene.restartGame(mode: newMode)
        syncFromState()
        sceneDidTriggerStatusMessage("Switched to \(newMode.rawValue) Mode", isWarning: false)
    }

    public func sceneDidUpdateHUD() {
        DispatchQueue.main.async { [weak self] in
            self?.syncFromState()
        }
    }

    public func sceneDidUpdateViewport(gridRect: CGRect, edgeThreats: [EdgeThreatIndicator]) {
        DispatchQueue.main.async { [weak self] in
            self?.viewportGridRect = gridRect
            self?.edgeThreats = edgeThreats
        }
    }

    public func sceneDidTriggerStatusMessage(_ text: String, isWarning: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.toastWorkItem?.cancel()
            self.toastMessage = text
            self.toastIsWarning = isWarning
            let work = DispatchWorkItem { [weak self] in
                withAnimation(.easeOut(duration: 0.35)) {
                    self?.toastMessage = nil
                }
            }
            self.toastWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: work)
        }
    }
}

/// Native NSViewRepresentable hosting SKView with rock-solid keyboard focus & mouse tracking on macOS
public struct FocusableSpriteView: NSViewRepresentable {
    public let scene: PlanetScene

    public func makeNSView(context: Context) -> KeySKView {
        let skView = KeySKView()
        skView.ignoresSiblingOrder = true
        skView.preferredFramesPerSecond = 60
        skView.presentScene(scene)
        DispatchQueue.main.async {
            skView.window?.makeFirstResponder(skView)
        }
        return skView
    }

    public func updateNSView(_ nsView: KeySKView, context: Context) {
        if nsView.scene !== scene {
            nsView.presentScene(scene)
        }
    }
}

public final class KeySKView: SKView {
    public override var acceptsFirstResponder: Bool { true }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }

    public override func keyDown(with event: NSEvent) {
        if let pScene = scene as? PlanetScene {
            pScene.handleKeyEvent(event)
        } else {
            super.keyDown(with: event)
        }
    }
}

public struct ContentView: View {
    @StateObject private var controller = GameController()
    @State private var showIntroOnLaunch = true
    @State private var showHelp = false

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            // Top Atlas Telemetry Bar
            topHUD

            // Secondary Visual Settings Strip (Zoom Slider, Grid, Toggles)
            settingsStrip

            // Main 50x50 Planetary SpriteKit Viewport + Overlays
            ZStack {
                FocusableSpriteView(scene: controller.scene)

                if controller.showEdgeThreats {
                    EdgeThreatsOverlay(threats: controller.edgeThreats)
                }

                // Subtle Vignette
                RadialGradient(
                    colors: [.clear, .black.opacity(0.45)],
                    center: .center,
                    startRadius: 260,
                    endRadius: 820
                )
                .allowsHitTesting(false)

                // Toast Notification Banner & Free-Look Scouting Pill
                VStack(spacing: 8) {
                    if controller.isFreeLooking {
                        Button(action: { controller.scene.recenterCamera() }) {
                            HStack(spacing: 8) {
                                Text("SCOUTING MAP")
                                    .font(.system(size: 11, weight: .heavy, design: .monospaced))
                                    .foregroundColor(.orange)
                                Text("•  Click to Recenter on Spaceman (H)")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundColor(.white)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color(red: 0.07, green: 0.10, blue: 0.18).opacity(0.94))
                            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.orange.opacity(0.85), lineWidth: 1.2))
                            .cornerRadius(20)
                            .shadow(color: .black.opacity(0.6), radius: 8)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 12)
                    }

                    if let msg = controller.toastMessage {
                        Text(msg)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                (controller.toastIsWarning ? Color.red : Color.cyan)
                                    .opacity(0.28)
                                    .background(Color(red: 0.05, green: 0.08, blue: 0.14).opacity(0.92))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(controller.toastIsWarning ? Color.red.opacity(0.8) : Color.cyan.opacity(0.75), lineWidth: 1)
                            )
                            .cornerRadius(6)
                            .padding(.top, controller.isFreeLooking ? 0 : 14)
                            .allowsHitTesting(false)
                    }
                    Spacer()
                }

                // Bottom-Right 50x50 Surface Radar Minimap (click/drag to scout!)
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        RadarView(
                            playerPos: controller.playerPos,
                            sentinels: controller.sentinelsSnapshot,
                            debris: controller.debrisSnapshot,
                            pickups: controller.pickupsSnapshot,
                            viewportRect: controller.viewportGridRect,
                            onScoutPoint: { gx, gy in
                                controller.scene.panCameraToGrid(gx: gx, gy: gy)
                            }
                        )
                        .padding(14)
                    }
                }

                // Fresh-Open Instructions Overlay (pops up automatically on app launch!)
                if showIntroOnLaunch {
                    ZStack {
                        Color.black.opacity(0.62)
                            .ignoresSafeArea()
                        RulesHelpSheet(isPresented: $showIntroOnLaunch, isFirstLaunch: true)
                            .shadow(color: .black.opacity(0.85), radius: 28)
                    }
                }

                // Level Cleared Warp Overlay
                if controller.isLevelComplete {
                    levelClearedOverlay
                }

                // Game Over Overlay
                if controller.isGameOver {
                    gameOverOverlay
                }
            }

            // Bottom Command Action Dock
            bottomDock
        }
        .background(Color(red: 0.04, green: 0.06, blue: 0.11))
        .sheet(isPresented: $showHelp) {
            RulesHelpSheet(isPresented: $showHelp)
        }
    }

    private var topHUD: some View {
        HStack(spacing: 16) {
            HStack(spacing: 10) {
                AtlasDiamondBadge()
                VStack(alignment: .leading, spacing: 1) {
                    Text("NMS SENTINELS")
                        .font(.system(size: 13, weight: .heavy, design: .monospaced))
                        .foregroundColor(.white)
                    Text("LVL \(String(format: "%02d", controller.level)) • \(controller.planetName.uppercased()) (\(controller.biomeTitle))")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(.cyan.opacity(0.85))
                }
            }

            // Hybrid | Classic Switcher
            HStack(spacing: 2) {
                ForEach(GameMode.allCases, id: \.self) { m in
                    Button(m.rawValue.uppercased()) {
                        controller.switchMode(to: m)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(controller.mode == m ? Color.cyan.opacity(0.32) : Color.clear)
                    .foregroundColor(controller.mode == m ? .white : .gray)
                    .cornerRadius(4)
                }
            }
            .padding(2)
            .background(Color.white.opacity(0.06))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.cyan.opacity(0.35), lineWidth: 1))
            .cornerRadius(6)

            Spacer()

            HStack(spacing: 18) {
                statBlock("SENTINELS", "\(controller.sentinelsRemaining)", .red)
                statBlock("SCORE", "\(controller.score)", .white)
                statBlock("HIGH SCORE", "\(controller.highScore)", .yellow)
                statBlock("POS / SECTOR", "\(controller.playerPos.x),\(controller.playerPos.y) • \(controller.sectorLabel)", .cyan)
                statBlock("HEADING", controller.playerFacing.label, .orange)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Color(red: 0.06, green: 0.09, blue: 0.16))
        .overlay(Rectangle().frame(height: 1).foregroundColor(Color.cyan.opacity(0.22)), alignment: .bottom)
    }

    private func statBlock(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(label)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundColor(.gray)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundColor(color)
        }
    }

    private var settingsStrip: some View {
        HStack(spacing: 18) {
            HStack(spacing: 8) {
                Text("ZOOM")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(.gray)
                Slider(value: $controller.zoomPixels, in: 48...82, step: 1)
                    .frame(width: 110)
                    .tint(.cyan)
                Text("\(Int(controller.zoomPixels))px")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.cyan)
                    .frame(width: 34, alignment: .leading)
            }

            HStack(spacing: 8) {
                Text("GRID")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(.gray)
                Slider(value: $controller.gridOpacityPct, in: 10...70, step: 1)
                    .frame(width: 86)
                    .tint(.cyan)
                Text("\(Int(controller.gridOpacityPct))%")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.cyan)
                    .frame(width: 30, alignment: .leading)
            }

            Toggle("Scanner Cones", isOn: $controller.showScannerCones)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.85))

            Toggle("Edge Threats", isOn: $controller.showEdgeThreats)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.85))

            Spacer()

            Button(controller.isMuted ? "Audio: Muted" : "Audio: On") {
                controller.isMuted.toggle()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, design: .monospaced))
            .foregroundColor(controller.isMuted ? .gray : .cyan)

            Button("Rules & Controls") {
                showHelp = true
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Color.cyan.opacity(0.16))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.cyan.opacity(0.45), lineWidth: 1))
            .cornerRadius(4)
            .foregroundColor(.cyan)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color(red: 0.05, green: 0.07, blue: 0.13))
        .overlay(Rectangle().frame(height: 1).foregroundColor(Color.white.opacity(0.08)), alignment: .bottom)
    }

    private var bottomDock: some View {
        HStack(spacing: 14) {
            // Inventory Counters
            HStack(spacing: 12) {
                resourceCapBadge("JETPACK", controller.jetpackCharges, controller.maxJetpackCharges, .orange)
                resourceBadge("EMP", controller.empCharges, .cyan)
                if controller.mode == .hybrid {
                    resourceBadge("SHIELD", controller.shieldCharges, Color(red: 0.18, green: 0.86, blue: 0.96))
                    resourceBadge("SUIT CORE", controller.extraLives, .green)
                }
            }

            Spacer()

            // Primary Action Buttons
            HStack(spacing: 10) {
                actionButton("Jetpack (\(controller.jetpackCharges)/\(controller.maxJetpackCharges))", shortcut: "Space", color: .orange, disabled: controller.jetpackCharges <= 0) {
                    controller.scene.triggerJetpackJump()
                }
                actionButton("EMP Blast (\(controller.empCharges))", shortcut: "B", color: .cyan, disabled: controller.empCharges <= 0) {
                    controller.scene.triggerEMPBlast()
                }
                actionButton(controller.mode == .hybrid ? "Wait (Safe)" : "Last Stand", shortcut: "L", color: .indigo) {
                    controller.scene.triggerWaitLoop()
                }
                actionButton("New Game", shortcut: "R", color: .gray) {
                    controller.scene.restartGame()
                }
            }

            Spacer()

            Text("Click tile to move • Drag map/radar to look around")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.gray)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(red: 0.06, green: 0.09, blue: 0.16))
        .overlay(Rectangle().frame(height: 1).foregroundColor(Color.cyan.opacity(0.22)), alignment: .top)
    }

    private func resourceCapBadge(_ title: String, _ count: Int, _ cap: Int, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundColor(.gray)
            Text("\(count)/\(cap)")
                .font(.system(size: 13, weight: .heavy, design: .monospaced))
                .foregroundColor(count > 0 ? color : .gray.opacity(0.6))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(color.opacity(count > 0 ? 0.5 : 0.18), lineWidth: 1))
        .cornerRadius(5)
    }

    private func resourceBadge(_ title: String, _ count: Int, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundColor(.gray)
            Text("\(count)")
                .font(.system(size: 13, weight: .heavy, design: .monospaced))
                .foregroundColor(count > 0 ? color : .gray.opacity(0.6))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(color.opacity(count > 0 ? 0.5 : 0.18), lineWidth: 1))
        .cornerRadius(5)
    }

    private func actionButton(_ label: String, shortcut: String, color: Color, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(label)
                    .font(.system(size: 12, weight: .semibold))
                Text(shortcut)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Color.black.opacity(0.35))
                    .cornerRadius(3)
            }
            .foregroundColor(disabled ? .gray : .white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(color.opacity(disabled ? 0.10 : 0.28))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(color.opacity(disabled ? 0.25 : 0.72), lineWidth: 1.2))
            .cornerRadius(6)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private var levelClearedOverlay: some View {
        let nextBiome = BiomeCatalog.biome(forLevel: controller.level + 1)
        return VStack(spacing: 14) {
            AtlasDiamondBadge()
            Text("SECTOR CLEARED")
                .font(.system(size: 22, weight: .heavy, design: .monospaced))
                .foregroundColor(.cyan)
            Text("All Sentinels on \(controller.planetName) neutralized.")
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.88))
            Text("Next Destination: Level \(controller.level + 1) — \(nextBiome.planetName) (\(nextBiome.biomeTitle))")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(.orange)

            Button("Warp to Next Planet (Return)") {
                controller.scene.advanceLevelWithWarp()
            }
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .bold, design: .monospaced))
            .foregroundColor(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(Color.cyan.opacity(0.35))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.cyan, lineWidth: 1.5))
            .cornerRadius(7)
        }
        .padding(28)
        .background(Color(red: 0.05, green: 0.08, blue: 0.15).opacity(0.95))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.cyan.opacity(0.8), lineWidth: 1.5))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.8), radius: 22)
    }

    private var gameOverOverlay: some View {
        VStack(spacing: 14) {
            AtlasDiamondBadge()
            Text("EXOSUIT TERMINATED")
                .font(.system(size: 22, weight: .heavy, design: .monospaced))
                .foregroundColor(.red)
            if let reason = controller.deathReason {
                Text(reason)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.9))
            }
            HStack(spacing: 24) {
                statBlock("LEVEL REACHED", "\(controller.level)", .cyan)
                statBlock("FINAL SCORE", "\(controller.score)", .white)
                statBlock("HIGH SCORE", "\(controller.highScore)", .yellow)
            }
            .padding(.vertical, 4)

            HStack(spacing: 12) {
                Button("Play Again (Return)") {
                    controller.scene.restartGame()
                }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(Color.red.opacity(0.38))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.red.opacity(0.9), lineWidth: 1.5))
                .cornerRadius(7)

                Button("Switch to \(controller.mode == .hybrid ? "Classic" : "Hybrid")") {
                    controller.switchMode(to: controller.mode == .hybrid ? .classic : .hybrid)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundColor(.cyan)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.cyan.opacity(0.16))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.cyan.opacity(0.6), lineWidth: 1.2))
                .cornerRadius(7)
            }
        }
        .padding(28)
        .background(Color(red: 0.06, green: 0.07, blue: 0.13).opacity(0.96))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.red.opacity(0.75), lineWidth: 1.5))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.85), radius: 24)
    }
}

public final class AppDelegate: NSObject, NSApplicationDelegate {
    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
public struct NMSSentinelsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    public init() {}

    public var body: some Scene {
        WindowGroup("NMS Sentinels") {
            ContentView()
                .frame(minWidth: 1020, minHeight: 700)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1280, height: 840)
    }
}
