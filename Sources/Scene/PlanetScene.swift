import Foundation
import SpriteKit
import AppKit

public struct EdgeThreatIndicator: Identifiable, Sendable {
    public let id: UUID
    public let angle: Double    // radians from screen center (SpriteKit +Y up -> convert in SwiftUI)
    public let urgency: Double  // 0.3 .. 1.0
}

public protocol PlanetSceneDelegate: AnyObject {
    func sceneDidUpdateHUD()
    func sceneDidUpdateViewport(gridRect: CGRect, edgeThreats: [EdgeThreatIndicator])
    func sceneDidTriggerStatusMessage(_ text: String, isWarning: Bool)
}

public final class PlanetScene: SKScene {
    public static let baseTileSize: CGFloat = 64.0

    public weak var gameDelegate: PlanetSceneDelegate?
    public let gameState: GameState

    // User-tunable visual settings (0% flat curve, always zoomed in; starts at widest/minimum zoom!)
    public var zoomTilePixels: CGFloat = 48.0 {
        didSet { updateCameraScale() }
    }
    public var gridOpacity: CGFloat = 0.32 {
        didSet { rebuildGridOverlay() }
    }
    public var showSectors: Bool = true {
        didSet { rebuildGridOverlay() }
    }
    public var showScannerCones: Bool = true {
        didSet { updateScannerConeVisibility() }
    }
    public var showEdgeThreats: Bool = true {
        didSet { publishViewportMetrics() }
    }

    // Scene layers
    private let camNode = SKCameraNode()
    private let terrainLayer = SKNode()
    private let gridLayer = SKNode()
    private let floraLayer = SKNode()
    private let movePadLayer = SKNode()
    private let coneLayer = SKNode()
    private let debrisLayer = SKNode()
    private let pickupLayer = SKNode()
    private let sentinelLayer = SKNode()
    private let heroLayer = SKNode()
    private let fxLayer = SKNode()

    // Cached textures
    private var heroTextures: [Direction8: SKTexture] = [:]
    private var sentinelTextures: [Direction8: SKTexture] = [:]
    private var debrisTexture: SKTexture!
    private var coneTexture: SKTexture!
    private var pickupTextures: [PickupKind: SKTexture] = [:]
    private var currentBiomeId: String = ""

    // Active nodes
    private let heroContainer = SKNode()
    private let heroSprite = SKSpriteNode()
    private let heroShadow = SKShapeNode()
    private let shieldNode = SKShapeNode()
    private let jetFlameLeft = SKShapeNode()
    private let jetFlameRight = SKShapeNode()

    private var sentinelNodes: [UUID: SKNode] = [:]
    private var sentinelConeNodes: [UUID: SKSpriteNode] = [:]
    private var debrisNodes: [UUID: SKNode] = [:]
    private var pickupNodes: [UUID: SKNode] = [:]

    private var hoverTile: GridPos? = nil
    public private(set) var isFreeLooking: Bool = false
    private var dragStartWinPt: CGPoint? = nil
    private var dragStartCamPt: CGPoint = .zero
    private var didDragPan: Bool = false
    private var isAnimatingTurn: Bool = false
    private var isWaitingLoop: Bool = false
    private var waitTimer: TimeInterval = 0
    private var lastUpdateTime: TimeInterval = 0
    private var elapsedTime: TimeInterval = 0
    private var trackingArea: NSTrackingArea?

    public init(gameState: GameState) {
        self.gameState = gameState
        super.init(size: CGSize(width: 1200, height: 760))
        self.scaleMode = .resizeFill
        self.anchorPoint = CGPoint(x: 0.5, y: 0.5)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) not used")
    }

    // MARK: - Coordinate Conversion (Grid y=0 at North/Top -> SpriteKit +Y Up)

    private func worldPoint(for pos: GridPos) -> CGPoint {
        let ts = Self.baseTileSize
        let wx = (CGFloat(pos.x) + 0.5) * ts
        let wy = (CGFloat(GameState.boardRows - 1 - pos.y) + 0.5) * ts
        return CGPoint(x: wx, y: wy)
    }

    private func gridPos(for worldPt: CGPoint) -> GridPos? {
        let ts = Self.baseTileSize
        let gx = Int(floor(worldPt.x / ts))
        let rowFromBottom = Int(floor(worldPt.y / ts))
        let gy = GameState.boardRows - 1 - rowFromBottom
        let p = GridPos(gx, gy)
        return gameState.isInsideBoard(p) ? p : nil
    }

    // MARK: - Lifecycle

    public override func didMove(to view: SKView) {
        super.didMove(to: view)
        loadSpriteTextures()
        buildProceduralNodeTextures()
        setupLayers()
        setupHeroNode()
        setupTrackingArea(in: view)
        rebuildLevelVisuals(snapCamera: true)
    }

    public override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        updateCameraScale()
        if let v = view {
            setupTrackingArea(in: v)
        }
        publishViewportMetrics()
    }

    private func setupTrackingArea(in view: SKView) {
        if let old = trackingArea {
            view.removeTrackingArea(old)
        }
        let area = NSTrackingArea(
            rect: view.bounds,
            options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: view,
            userInfo: nil
        )
        view.addTrackingArea(area)
        trackingArea = area
    }

    private func setupLayers() {
        removeAllChildren()
        camera = camNode
        addChild(camNode)

        terrainLayer.zPosition = 0
        gridLayer.zPosition = 10
        floraLayer.zPosition = 15
        movePadLayer.zPosition = 20
        coneLayer.zPosition = 25
        debrisLayer.zPosition = 30
        pickupLayer.zPosition = 35
        sentinelLayer.zPosition = 40
        heroLayer.zPosition = 50
        fxLayer.zPosition = 60

        addChild(terrainLayer)
        addChild(gridLayer)
        addChild(floraLayer)
        addChild(movePadLayer)
        addChild(coneLayer)
        addChild(debrisLayer)
        addChild(pickupLayer)
        addChild(sentinelLayer)
        addChild(heroLayer)
        addChild(fxLayer)
    }

    // MARK: - Asset Loading

    private func loadSpriteImage(named name: String) -> NSImage? {
        if let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Sprites"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        if let url = Bundle.main.url(forResource: name, withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        // Fallback for running from source directory during development
        let devPath = FileManager.default.currentDirectoryPath + "/Assets/Sprites/\(name).png"
        if let img = NSImage(contentsOfFile: devPath) {
            return img
        }
        let absPath = "/Users/andrevandal/Documents/AI-Jobs/NMS-Sentinels/Assets/Sprites/\(name).png"
        return NSImage(contentsOfFile: absPath)
    }

    private func loadSpriteTextures() {
        for dir in Direction8.allCases {
            if let hImg = loadSpriteImage(named: "hero_\(dir.label)") {
                let tex = SKTexture(image: hImg)
                tex.filteringMode = .linear
                heroTextures[dir] = tex
            }
            if let sImg = loadSpriteImage(named: "sentinel_\(dir.label)") {
                let tex = SKTexture(image: sImg)
                tex.filteringMode = .linear
                sentinelTextures[dir] = tex
            }
        }
    }

    private func buildProceduralNodeTextures() {
        debrisTexture = makeDebrisTexture()
        coneTexture = makeScannerConeTexture()
        for kind in PickupKind.allCases {
            pickupTextures[kind] = makePickupTexture(kind: kind)
        }
    }

    private func makeDebrisTexture() -> SKTexture {
        let sz = 128
        let cs = CGColorSpaceCreateDeviceRGB()
        var buf = [UInt8](repeating: 0, count: sz * sz * 4)
        let ctx = CGContext(
            data: &buf, width: sz, height: sz, bitsPerComponent: 8,
            bytesPerRow: sz * 4, space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let c = CGFloat(sz) * 0.5

        // Scorched crater decal
        let scorchColors = [
            CGColor(red: 0.04, green: 0.03, blue: 0.05, alpha: 0.78),
            CGColor(red: 0.14, green: 0.07, blue: 0.05, alpha: 0.38),
            CGColor(red: 0, green: 0, blue: 0, alpha: 0)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: scorchColors, locations: [0, 0.55, 1]) {
            ctx.drawRadialGradient(grad, startCenter: CGPoint(x: c, y: c - 4), startRadius: 4, endCenter: CGPoint(x: c, y: c - 4), endRadius: 56, options: [])
        }

        // Subtle orange ember pool
        let emberColors = [
            CGColor(red: 0.98, green: 0.45, blue: 0.09, alpha: 0.42),
            CGColor(red: 0.98, green: 0.45, blue: 0.09, alpha: 0)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: emberColors, locations: [0, 1]) {
            ctx.drawRadialGradient(grad, startCenter: CGPoint(x: c, y: c), startRadius: 2, endCenter: CGPoint(x: c, y: c), endRadius: 40, options: [])
        }

        // 3 tumbled metallic cylindrical Sentinel combat canisters
        let cans: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (-16, 8, -0.45, 42, 24),
            (16, -6, 0.52, 44, 25),
            (-2, 16, 0.18, 36, 20)
        ]
        for (ox, oy, rot, w, h) in cans {
            ctx.saveGState()
            ctx.translateBy(x: c + ox, y: c + oy)
            ctx.rotate(by: rot)
            let rect = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
            let shadowRect = rect.offsetBy(dx: 2, dy: -3)
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.5))
            ctx.addPath(CGPath(roundedRect: shadowRect, cornerWidth: 6, cornerHeight: 6, transform: nil))
            ctx.fillPath()

            let path = CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil)
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            let metalColors = [
                CGColor(red: 0.64, green: 0.70, blue: 0.78, alpha: 1),
                CGColor(red: 0.40, green: 0.46, blue: 0.55, alpha: 1),
                CGColor(red: 0.18, green: 0.22, blue: 0.29, alpha: 1)
            ] as CFArray
            if let mgrad = CGGradient(colorsSpace: cs, colors: metalColors, locations: [0, 0.45, 1]) {
                ctx.drawLinearGradient(mgrad, start: CGPoint(x: 0, y: h / 2), end: CGPoint(x: 0, y: -h / 2), options: [])
            }
            // Sentinel red & bronze collar stripes
            ctx.setFillColor(CGColor(red: 0.78, green: 0.14, blue: 0.14, alpha: 1))
            ctx.fill(CGRect(x: -w * 0.34, y: -h / 2, width: w * 0.14, height: h))
            ctx.setFillColor(CGColor(red: 0.48, green: 0.43, blue: 0.38, alpha: 1))
            ctx.fill(CGRect(x: w * 0.18, y: -h / 2, width: w * 0.12, height: h))
            ctx.restoreGState()

            ctx.setStrokeColor(CGColor(red: 0.06, green: 0.09, blue: 0.14, alpha: 1))
            ctx.setLineWidth(2.0)
            ctx.addPath(path)
            ctx.strokePath()

            // Molten orange breach crack
            ctx.setStrokeColor(CGColor(red: 1.0, green: 0.58, blue: 0.18, alpha: 1))
            ctx.setLineWidth(2.2)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: -w * 0.08, y: h * 0.32))
            ctx.addLine(to: CGPoint(x: w * 0.05, y: 0))
            ctx.addLine(to: CGPoint(x: -w * 0.02, y: -h * 0.3))
            ctx.strokePath()
            ctx.restoreGState()
        }

        let tex = SKTexture(cgImage: ctx.makeImage()!)
        tex.filteringMode = .linear
        return tex
    }

    private func makeScannerConeTexture() -> SKTexture {
        let w = 220, h = 140
        let cs = CGColorSpaceCreateDeviceRGB()
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(
            data: &buf, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w * 4, space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let cy = CGFloat(h) * 0.5
        ctx.beginPath()
        ctx.move(to: CGPoint(x: 4, y: cy))
        ctx.addLine(to: CGPoint(x: CGFloat(w - 4), y: 8))
        ctx.addLine(to: CGPoint(x: CGFloat(w - 4), y: CGFloat(h - 8)))
        ctx.closePath()
        ctx.clip()

        let colors = [
            CGColor(red: 0.96, green: 0.24, blue: 0.24, alpha: 0.45),
            CGColor(red: 0.94, green: 0.22, blue: 0.22, alpha: 0.18),
            CGColor(red: 0.94, green: 0.22, blue: 0.22, alpha: 0.0)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 0.52, 1]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 4, y: cy), end: CGPoint(x: CGFloat(w - 4), y: cy), options: [])
        }
        let tex = SKTexture(cgImage: ctx.makeImage()!)
        tex.filteringMode = .linear
        return tex
    }

    private func makePickupTexture(kind: PickupKind) -> SKTexture {
        let sz = 96
        let cs = CGColorSpaceCreateDeviceRGB()
        var buf = [UInt8](repeating: 0, count: sz * sz * 4)
        let ctx = CGContext(
            data: &buf, width: sz, height: sz, bitsPerComponent: 8,
            bytesPerRow: sz * 4, space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let c = CGFloat(sz) * 0.5

        let (r, g, b): (CGFloat, CGFloat, CGFloat) = {
            switch kind {
            case .shield:         return (0.14, 0.84, 0.94)
            case .emp:            return (0.24, 0.74, 0.98)
            case .extraLife:      return (0.30, 0.92, 0.54)
            case .deuteriumPlant: return (0.16, 0.56, 1.00)
            }
        }()

        // Halo glow
        let glowCols = [
            CGColor(red: r, green: g, blue: b, alpha: 0.55),
            CGColor(red: r, green: g, blue: b, alpha: 0.0)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: glowCols, locations: [0, 1]) {
            ctx.drawRadialGradient(grad, startCenter: CGPoint(x: c, y: c), startRadius: 4, endCenter: CGPoint(x: c, y: c), endRadius: 44, options: [])
        }

        switch kind {
        case .shield:
            ctx.beginPath()
            let rad: CGFloat = 24
            for i in 0..<6 {
                let a = CGFloat(i) * (.pi / 3.0) + .pi / 2.0
                let pt = CGPoint(x: c + cos(a) * rad, y: c + sin(a) * rad)
                i == 0 ? ctx.move(to: pt) : ctx.addLine(to: pt)
            }
            ctx.closePath()
            ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 0.92))
            ctx.fillPath()
            ctx.setStrokeColor(CGColor(red: 0.92, green: 0.99, blue: 1, alpha: 1))
            ctx.setLineWidth(2.6)
            ctx.beginPath()
            for i in 0..<6 {
                let a = CGFloat(i) * (.pi / 3.0) + .pi / 2.0
                let pt = CGPoint(x: c + cos(a) * rad, y: c + sin(a) * rad)
                i == 0 ? ctx.move(to: pt) : ctx.addLine(to: pt)
            }
            ctx.closePath()
            ctx.strokePath()
            ctx.setFillColor(CGColor(red: 0.92, green: 0.99, blue: 1, alpha: 0.95))
            ctx.fillEllipse(in: CGRect(x: c - 8, y: c - 8, width: 16, height: 16))

        case .emp:
            ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 0.95))
            ctx.fillEllipse(in: CGRect(x: c - 20, y: c - 20, width: 40, height: 40))
            ctx.setStrokeColor(CGColor(red: 0.88, green: 0.97, blue: 1, alpha: 1))
            ctx.setLineWidth(2.8)
            ctx.strokeEllipse(in: CGRect(x: c - 26, y: c - 10, width: 52, height: 20))
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
            ctx.fillEllipse(in: CGRect(x: c - 7, y: c - 7, width: 14, height: 14))

        case .extraLife:
            let rect = CGRect(x: c - 18, y: c - 22, width: 36, height: 44)
            let p = CGPath(roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)
            ctx.setFillColor(CGColor(red: 0.08, green: 0.36, blue: 0.22, alpha: 0.95))
            ctx.addPath(p); ctx.fillPath()
            ctx.setStrokeColor(CGColor(red: 0.72, green: 1.0, blue: 0.82, alpha: 1))
            ctx.setLineWidth(2.5)
            ctx.addPath(p); ctx.strokePath()
            // Glowing green medical/exosuit cross core
            ctx.setFillColor(CGColor(red: 0.42, green: 1.0, blue: 0.65, alpha: 1))
            ctx.fill(CGRect(x: c - 11, y: c - 4, width: 22, height: 8))
            ctx.fill(CGRect(x: c - 4, y: c - 11, width: 8, height: 22))

        case .deuteriumPlant:
            // Glowing blue No Man's Sky Deuterium-rich alien plant (radiant fronds + bright core bulb)
            let baseY = c - 18
            // Dark rocky root base
            ctx.setFillColor(CGColor(red: 0.08, green: 0.16, blue: 0.34, alpha: 0.95))
            ctx.fillEllipse(in: CGRect(x: c - 15, y: baseY - 6, width: 30, height: 12))

            // 5 sweeping bioluminescent blue alien fronds/leaves
            let fronds: [(CGFloat, CGFloat, CGFloat)] = [
                (-0.78, 30, 8), (-0.38, 38, 9), (0.0, 42, 10), (0.38, 38, 9), (0.78, 30, 8)
            ]
            for (angle, len, width) in fronds {
                ctx.saveGState()
                ctx.translateBy(x: c, y: baseY)
                ctx.rotate(by: angle)
                let leaf = CGMutablePath()
                leaf.move(to: CGPoint(x: 0, y: 0))
                leaf.addQuadCurve(to: CGPoint(x: 0, y: len), control: CGPoint(x: -width, y: len * 0.52))
                leaf.addQuadCurve(to: CGPoint(x: 0, y: 0), control: CGPoint(x: width, y: len * 0.52))
                leaf.closeSubpath()
                ctx.setFillColor(CGColor(red: 0.15, green: 0.58, blue: 1.0, alpha: 0.90))
                ctx.addPath(leaf); ctx.fillPath()
                ctx.setStrokeColor(CGColor(red: 0.70, green: 0.92, blue: 1.0, alpha: 0.95))
                ctx.setLineWidth(1.5)
                ctx.addPath(leaf); ctx.strokePath()
                // Glowing blue tip spore
                ctx.setFillColor(CGColor(red: 0.80, green: 0.96, blue: 1.0, alpha: 1.0))
                ctx.fillEllipse(in: CGRect(x: -3, y: len - 5, width: 6, height: 6))
                ctx.restoreGState()
            }

            // Bright pulsing Deuterium crystal core bulb at center
            let coreCols = [
                CGColor(red: 0.92, green: 0.98, blue: 1.0, alpha: 1.0),
                CGColor(red: 0.28, green: 0.74, blue: 1.0, alpha: 0.92),
                CGColor(red: 0.10, green: 0.42, blue: 0.95, alpha: 0.0)
            ] as CFArray
            if let cg = CGGradient(colorsSpace: cs, colors: coreCols, locations: [0, 0.48, 1]) {
                ctx.drawRadialGradient(cg, startCenter: CGPoint(x: c, y: baseY + 14), startRadius: 2, endCenter: CGPoint(x: c, y: baseY + 14), endRadius: 18, options: [])
            }
        }

        let tex = SKTexture(cgImage: ctx.makeImage()!)
        tex.filteringMode = .linear
        return tex
    }

    // MARK: - Hero Setup

    private func setupHeroNode() {
        heroLayer.removeAllChildren()
        heroContainer.removeAllChildren()

        let shadowPath = CGPath(ellipseIn: CGRect(x: -22, y: -12, width: 44, height: 24), transform: nil)
        heroShadow.path = shadowPath
        heroShadow.fillColor = NSColor(calibratedRed: 0, green: 0, blue: 0, alpha: 0.58)
        heroShadow.strokeColor = .clear
        heroShadow.position = CGPoint(x: 0, y: -12)
        heroShadow.zPosition = 0
        heroContainer.addChild(heroShadow)

        // Jetpack twin flames (hidden unless flying)
        let flamePath = CGMutablePath()
        flamePath.move(to: CGPoint(x: -6, y: 0))
        flamePath.addLine(to: CGPoint(x: 6, y: 0))
        flamePath.addLine(to: CGPoint(x: 0, y: -44))
        flamePath.closeSubpath()
        for (node, ox) in [(jetFlameLeft, CGFloat(-8)), (jetFlameRight, CGFloat(8))] {
            node.path = flamePath
            node.fillColor = NSColor(calibratedRed: 1.0, green: 0.56, blue: 0.16, alpha: 0.92)
            node.strokeColor = NSColor(calibratedRed: 0.45, green: 0.85, blue: 1.0, alpha: 0.85)
            node.lineWidth = 1.6
            node.glowWidth = 6.0
            node.position = CGPoint(x: ox, y: -4)
            node.zPosition = 1
            node.isHidden = true
            heroContainer.addChild(node)
        }

        heroSprite.anchorPoint = CGPoint(x: 0.5, y: 0.20)
        heroSprite.position = CGPoint(x: 0, y: -12)
        heroSprite.zPosition = 2
        heroContainer.addChild(heroSprite)

        // Exosuit Shield translucent cyan bubble
        let sr: CGFloat = 42
        shieldNode.path = CGPath(ellipseIn: CGRect(x: -sr, y: -sr, width: sr * 2, height: sr * 2), transform: nil)
        shieldNode.fillColor = NSColor(calibratedRed: 0.22, green: 0.78, blue: 0.98, alpha: 0.14)
        shieldNode.strokeColor = NSColor(calibratedRed: 0.49, green: 0.88, blue: 1.0, alpha: 0.78)
        shieldNode.lineWidth = 2.2
        shieldNode.glowWidth = 5.0
        shieldNode.position = CGPoint(x: 0, y: 18)
        shieldNode.zPosition = 3
        shieldNode.isHidden = true
        heroContainer.addChild(shieldNode)

        heroLayer.addChild(heroContainer)
    }

    private func updateHeroAppearance() {
        if let tex = heroTextures[gameState.playerFacing] {
            heroSprite.texture = tex
            let targetH = Self.baseTileSize * 1.24
            let aspect = tex.size().width / max(1, tex.size().height)
            heroSprite.size = CGSize(width: targetH * aspect, height: targetH)
        }
        shieldNode.isHidden = !(gameState.mode == .hybrid && gameState.shieldCharges > 0)
    }

    // MARK: - Level / Biome Visual Construction

    public func rebuildLevelVisuals(snapCamera: Bool) {
        isWaitingLoop = false
        isAnimatingTurn = false
        let biome = BiomeCatalog.biome(forLevel: gameState.level)
        backgroundColor = NSColor(
            calibratedRed: biome.voidColor.0,
            green: biome.voidColor.1,
            blue: biome.voidColor.2,
            alpha: 1.0
        )

        if currentBiomeId != biome.id || terrainLayer.children.isEmpty {
            currentBiomeId = biome.id
            buildTerrainSurface(for: biome)
            buildFloraProps(for: biome)
        }

        rebuildGridOverlay()
        rebuildAllEntities()

        let heroPt = worldPoint(for: gameState.playerPos)
        heroContainer.position = heroPt
        updateHeroAppearance()
        rebuildMovementPad()

        if snapCamera {
            isFreeLooking = false
            camNode.position = heroPt
        }
        updateCameraScale()
        publishViewportMetrics()
        gameDelegate?.sceneDidUpdateHUD()
    }

    private func buildTerrainSurface(for biome: PlanetBiome) {
        terrainLayer.removeAllChildren()
        let cgImg = BiomeTextureCache.shared.terrainImage(for: biome)
        let tex = SKTexture(cgImage: cgImg)
        tex.filteringMode = .linear

        let ts = Self.baseTileSize
        let patchTiles = 8
        let patchSize = CGFloat(patchTiles) * ts // 512pt matches 512px texture 1:1
        let boardW = CGFloat(GameState.boardCols) * ts
        let boardH = CGFloat(GameState.boardRows) * ts

        // Crop seamlessly at exact 50x50 boundary using SKCropNode so perimeter edge is razor sharp
        let crop = SKCropNode()
        let mask = SKSpriteNode(color: .white, size: CGSize(width: boardW, height: boardH))
        mask.position = CGPoint(x: boardW * 0.5, y: boardH * 0.5)
        crop.maskNode = mask

        let countX = Int(ceil(Double(GameState.boardCols) / Double(patchTiles)))
        let countY = Int(ceil(Double(GameState.boardRows) / Double(patchTiles)))
        for py in 0..<countY {
            for px in 0..<countX {
                let sp = SKSpriteNode(texture: tex, size: CGSize(width: patchSize, height: patchSize))
                sp.anchorPoint = CGPoint(x: 0, y: 0)
                sp.position = CGPoint(x: CGFloat(px) * patchSize, y: CGFloat(py) * patchSize)
                crop.addChild(sp)
            }
        }
        terrainLayer.addChild(crop)
    }

    private func buildFloraProps(for biome: PlanetBiome) {
        floraLayer.removeAllChildren()
        let ts = Self.baseTileSize
        let seed = biome.seedOffset * 17 + gameState.level * 31
        func h(_ i: Int, _ j: Int) -> Double {
            var n = Int32(truncatingIfNeeded: i &* 374761393 &+ j &* 668265263 &+ seed &* 1442695041)
            n = (n ^ (n >> 13)) &* 1274126177
            return Double(UInt32(bitPattern: n ^ (n >> 16))) / 4294967295.0
        }

        let cryCol = NSColor(calibratedRed: biome.crystalColor.0, green: biome.crystalColor.1, blue: biome.crystalColor.2, alpha: 0.72)
        let mossCol = NSColor(calibratedRed: biome.floraColor.0, green: biome.floraColor.1, blue: biome.floraColor.2, alpha: 0.18)

        for i in 0..<85 {
            let gx = 1.0 + h(i, 1) * Double(GameState.boardCols - 2)
            let gy = 1.0 + h(i, 2) * Double(GameState.boardRows - 2)
            let pt = CGPoint(x: CGFloat(gx) * ts, y: CGFloat(gy) * ts)
            if i % 3 == 0 {
                // Tiny alien crystal cluster at seam
                let cluster = SKNode()
                cluster.position = pt
                let sz = CGFloat(10 + h(i, 3) * 14)
                for (ox, rot, sc) in [(-4.0, 0.35, 0.7), (4.0, -0.32, 0.62), (0.0, 0.04, 1.0)] {
                    let p = CGMutablePath()
                    p.move(to: CGPoint(x: -sz * 0.2 * CGFloat(sc), y: 0))
                    p.addLine(to: CGPoint(x: 0, y: sz * CGFloat(sc)))
                    p.addLine(to: CGPoint(x: sz * 0.2 * CGFloat(sc), y: 0))
                    p.closeSubpath()
                    let shard = SKShapeNode(path: p)
                    shard.fillColor = cryCol
                    shard.strokeColor = .clear
                    shard.glowWidth = 3.0
                    shard.position = CGPoint(x: CGFloat(ox), y: 0)
                    shard.zRotation = CGFloat(rot)
                    cluster.addChild(shard)
                }
                floraLayer.addChild(cluster)
            } else {
                let rad = CGFloat(10 + h(i, 4) * 18)
                let moss = SKShapeNode(ellipseOf: CGSize(width: rad * 2, height: rad * 1.3))
                moss.fillColor = mossCol
                moss.strokeColor = .clear
                moss.position = pt
                floraLayer.addChild(moss)
            }
        }
    }

    private func rebuildGridOverlay() {
        gridLayer.removeAllChildren()
        let biome = BiomeCatalog.biome(forLevel: gameState.level)
        let ts = Self.baseTileSize
        let cols = GameState.boardCols
        let rows = GameState.boardRows
        let boardW = CGFloat(cols) * ts
        let boardH = CGFloat(rows) * ts

        // Minor 1x1 gridlines
        let minorPath = CGMutablePath()
        for x in 1..<cols {
            if showSectors && x % 5 == 0 { continue }
            let px = CGFloat(x) * ts
            minorPath.move(to: CGPoint(x: px, y: 0))
            minorPath.addLine(to: CGPoint(x: px, y: boardH))
        }
        for y in 1..<rows {
            if showSectors && y % 5 == 0 { continue }
            let py = CGFloat(y) * ts
            minorPath.move(to: CGPoint(x: 0, y: py))
            minorPath.addLine(to: CGPoint(x: boardW, y: py))
        }
        let minorNode = SKShapeNode(path: minorPath)
        minorNode.strokeColor = NSColor(
            calibratedRed: biome.gridColor.0,
            green: biome.gridColor.1,
            blue: biome.gridColor.2,
            alpha: gridOpacity * 0.62
        )
        minorNode.lineWidth = 1.0
        gridLayer.addChild(minorNode)

        // Major 5x5 tactical sector gridlines + sector labels (A1..J10)
        if showSectors {
            let majorPath = CGMutablePath()
            for x in stride(from: 5, to: cols, by: 5) {
                let px = CGFloat(x) * ts
                majorPath.move(to: CGPoint(x: px, y: 0))
                majorPath.addLine(to: CGPoint(x: px, y: boardH))
            }
            for y in stride(from: 5, to: rows, by: 5) {
                let py = CGFloat(y) * ts
                majorPath.move(to: CGPoint(x: 0, y: py))
                majorPath.addLine(to: CGPoint(x: boardW, y: py))
            }
            let majorNode = SKShapeNode(path: majorPath)
            majorNode.strokeColor = NSColor(
                calibratedRed: biome.sectorColor.0,
                green: biome.sectorColor.1,
                blue: biome.sectorColor.2,
                alpha: min(0.85, gridOpacity * 1.65)
            )
            majorNode.lineWidth = 1.8
            gridLayer.addChild(majorNode)

            let labelAlpha = min(0.70, gridOpacity * 1.45)
            let labelColor = NSColor(
                calibratedRed: biome.sectorColor.0,
                green: biome.sectorColor.1,
                blue: biome.sectorColor.2,
                alpha: labelAlpha
            )
            for sy in 0..<10 {
                for sx in 0..<10 {
                    let letter = String(UnicodeScalar(65 + sx)!)
                    let lbl = SKLabelNode(text: "\(letter)\(sy + 1)")
                    lbl.fontName = "Menlo-Bold"
                    lbl.fontSize = 13
                    lbl.fontColor = labelColor
                    lbl.horizontalAlignmentMode = .left
                    lbl.verticalAlignmentMode = .top
                    let gx = sx * 5
                    let gy = sy * 5
                    lbl.position = CGPoint(
                        x: CGFloat(gx) * ts + 7,
                        y: CGFloat(rows - gy) * ts - 7
                    )
                    gridLayer.addChild(lbl)
                }
            }
        }

        // Glowing Amber 50x50 Perimeter Barrier
        let border = SKShapeNode(rect: CGRect(x: 0, y: 0, width: boardW, height: boardH))
        border.strokeColor = NSColor(calibratedRed: 0.98, green: 0.57, blue: 0.24, alpha: 0.92)
        border.lineWidth = 4.0
        border.glowWidth = 6.0
        gridLayer.addChild(border)
    }

    private func syncEntitiesAfterTurn() {
        let aliveSentinelIds = Set(gameState.sentinels.map(\.id))
        for (id, node) in sentinelNodes where !aliveSentinelIds.contains(id) {
            node.removeFromParent()
            sentinelNodes.removeValue(forKey: id)
            sentinelConeNodes[id]?.removeFromParent()
            sentinelConeNodes.removeValue(forKey: id)
        }
        for s in gameState.sentinels {
            if let node = sentinelNodes[s.id] {
                let pt = worldPoint(for: s.pos)
                node.removeAllActions()
                node.position = pt
                if let sp = node.childNode(withName: "sprite") as? SKSpriteNode,
                   let tex = sentinelTextures[s.facing] {
                    sp.texture = tex
                    let targetH = Self.baseTileSize * 1.06
                    let aspect = tex.size().width / max(1, tex.size().height)
                    sp.size = CGSize(width: targetH * aspect, height: targetH)
                }
                if let cone = sentinelConeNodes[s.id] {
                    cone.removeAllActions()
                    cone.position = pt
                    cone.zRotation = CGFloat(s.facing.spriteKitAngle)
                }
            } else {
                addSentinelNode(s)
            }
        }

        let aliveDebrisIds = Set(gameState.debris.map(\.id))
        for (id, node) in debrisNodes where !aliveDebrisIds.contains(id) {
            node.removeFromParent()
            debrisNodes.removeValue(forKey: id)
        }
        for d in gameState.debris where debrisNodes[d.id] == nil {
            addDebrisNode(d)
        }

        let alivePickupIds = Set(gameState.pickups.map(\.id))
        for (id, node) in pickupNodes where !alivePickupIds.contains(id) {
            node.removeFromParent()
            pickupNodes.removeValue(forKey: id)
        }
        for pk in gameState.pickups where pickupNodes[pk.id] == nil {
            addPickupNode(pk)
        }
    }

    private func rebuildAllEntities() {
        sentinelLayer.removeAllChildren()
        coneLayer.removeAllChildren()
        debrisLayer.removeAllChildren()
        pickupLayer.removeAllChildren()
        sentinelNodes.removeAll()
        sentinelConeNodes.removeAll()
        debrisNodes.removeAll()
        pickupNodes.removeAll()

        for d in gameState.debris {
            addDebrisNode(d)
        }
        for pk in gameState.pickups {
            addPickupNode(pk)
        }
        for s in gameState.sentinels {
            addSentinelNode(s)
        }
    }

    private func addSentinelNode(_ s: SentinelEntity) {
        let container = SKNode()
        container.position = worldPoint(for: s.pos)
        container.name = "sentinel_\(s.id.uuidString)"

        // Ground shadow
        let sh = SKShapeNode(ellipseOf: CGSize(width: 44, height: 22))
        sh.fillColor = NSColor(calibratedRed: 0, green: 0, blue: 0, alpha: 0.55)
        sh.strokeColor = .clear
        sh.position = CGPoint(x: 0, y: -12)
        sh.zPosition = 0
        container.addChild(sh)

        // Detailed Round 2 Sentinel Sprite
        let sp = SKSpriteNode()
        sp.name = "sprite"
        sp.zPosition = 2
        if let tex = sentinelTextures[s.facing] {
            sp.texture = tex
            let targetH = Self.baseTileSize * 1.06
            let aspect = tex.size().width / max(1, tex.size().height)
            sp.size = CGSize(width: targetH * aspect, height: targetH)
        }
        sp.position = CGPoint(x: 0, y: 8)
        container.addChild(sp)

        sentinelLayer.addChild(container)
        sentinelNodes[s.id] = container

        // Volumetric Red Scanner Cone on ground layer
        let cone = SKSpriteNode(texture: coneTexture, size: CGSize(width: Self.baseTileSize * 2.45, height: Self.baseTileSize * 1.65))
        cone.anchorPoint = CGPoint(x: 0.02, y: 0.5)
        cone.position = container.position
        cone.zRotation = CGFloat(s.facing.spriteKitAngle)
        cone.isHidden = !showScannerCones
        coneLayer.addChild(cone)
        sentinelConeNodes[s.id] = cone
    }

    private func updateScannerConeVisibility() {
        for cone in sentinelConeNodes.values {
            cone.isHidden = !showScannerCones
        }
    }

    private func addDebrisNode(_ d: DebrisEntity) {
        let node = SKNode()
        node.position = worldPoint(for: d.pos)

        let sp = SKSpriteNode(texture: debrisTexture, size: CGSize(width: Self.baseTileSize * 1.15, height: Self.baseTileSize * 1.15))
        sp.zRotation = CGFloat((d.seed % 7) - 3) * 0.14
        node.addChild(sp)

        debrisLayer.addChild(node)
        debrisNodes[d.id] = node
    }

    private func addPickupNode(_ pk: PickupEntity) {
        let node = SKNode()
        node.position = worldPoint(for: pk.pos)

        let ring = SKShapeNode(ellipseOf: CGSize(width: 36, height: 20))
        ring.strokeColor = NSColor(calibratedRed: 0.35, green: 0.85, blue: 1.0, alpha: 0.55)
        ring.fillColor = .clear
        ring.lineWidth = 1.4
        ring.position = CGPoint(x: 0, y: -12)
        node.addChild(ring)

        if let tex = pickupTextures[pk.kind] {
            let sp = SKSpriteNode(texture: tex, size: CGSize(width: 52, height: 52))
            sp.name = "icon"
            sp.position = CGPoint(x: 0, y: 6)
            node.addChild(sp)
        }

        pickupLayer.addChild(node)
        pickupNodes[pk.id] = node
    }

    // MARK: - Illuminated 8-Tile Movement Pad

    private func rebuildMovementPad() {
        movePadLayer.removeAllChildren()
        guard !gameState.isGameOver && !gameState.isLevelComplete else { return }

        let ts = Self.baseTileSize
        let p = gameState.playerPos

        // Player current tile warm amber highlight
        let curRect = CGRect(x: -ts * 0.48, y: -ts * 0.48, width: ts * 0.96, height: ts * 0.96)
        let curNode = SKShapeNode(rect: curRect, cornerRadius: 4)
        curNode.position = worldPoint(for: p)
        curNode.fillColor = NSColor(calibratedRed: 0.98, green: 0.57, blue: 0.24, alpha: 0.15)
        curNode.strokeColor = NSColor(calibratedRed: 0.98, green: 0.57, blue: 0.24, alpha: 0.72)
        curNode.lineWidth = 2.0
        movePadLayer.addChild(curNode)

        // 8 surrounding clickable movement tiles
        for dir in Direction8.allCases {
            let target = GridPos(p.x + dir.dx, p.y + dir.dy)
            guard gameState.isInsideBoard(target) else { continue }
            let blocked = gameState.hasDebris(at: target)
            let isHov = (hoverTile == target)

            let box = SKShapeNode(rect: curRect, cornerRadius: 4)
            box.position = worldPoint(for: target)
            if blocked {
                box.fillColor = NSColor(calibratedRed: 0.85, green: 0.20, blue: 0.20, alpha: 0.10)
                box.strokeColor = NSColor(calibratedRed: 0.85, green: 0.24, blue: 0.24, alpha: 0.35)
                box.lineWidth = 1.2
            } else {
                box.fillColor = NSColor(calibratedRed: 0.22, green: 0.75, blue: 0.98, alpha: isHov ? 0.30 : 0.11)
                box.strokeColor = NSColor(calibratedRed: 0.55, green: 0.88, blue: 1.0, alpha: isHov ? 0.95 : 0.45)
                box.lineWidth = isHov ? 2.4 : 1.3

                // Directional chevron
                let chev = CGMutablePath()
                chev.move(to: CGPoint(x: -5, y: -7))
                chev.addLine(to: CGPoint(x: 6, y: 0))
                chev.addLine(to: CGPoint(x: -5, y: 7))
                let cNode = SKShapeNode(path: chev)
                cNode.strokeColor = NSColor(calibratedRed: 0.82, green: 0.95, blue: 1.0, alpha: isHov ? 0.95 : 0.48)
                cNode.lineWidth = 2.0
                cNode.zRotation = CGFloat(dir.spriteKitAngle)
                box.addChild(cNode)
            }
            movePadLayer.addChild(box)
        }
    }

    // MARK: - Camera & Viewport Metrics

    private func updateCameraScale() {
        let clampedPixels = max(46.0, min(86.0, zoomTilePixels))
        // Base tile is 64pt -> scale = 64 / desiredPixels (smaller scale = more zoomed in)
        let s = Self.baseTileSize / clampedPixels
        camNode.setScale(s)
        publishViewportMetrics()
    }

    private func publishViewportMetrics() {
        guard size.width > 10, size.height > 10 else { return }
        let s = camNode.xScale
        let visibleW = size.width * s
        let visibleH = size.height * s
        let ts = Self.baseTileSize

        let minWorldX = camNode.position.x - visibleW * 0.5
        let maxWorldX = camNode.position.x + visibleW * 0.5
        let minWorldY = camNode.position.y - visibleH * 0.5
        let maxWorldY = camNode.position.y + visibleH * 0.5

        let gx0 = max(0, min(CGFloat(GameState.boardCols), minWorldX / ts))
        let gx1 = max(0, min(CGFloat(GameState.boardCols), maxWorldX / ts))
        let gyTop = max(0, min(CGFloat(GameState.boardRows), CGFloat(GameState.boardRows) - (maxWorldY / ts)))
        let gyBot = max(0, min(CGFloat(GameState.boardRows), CGFloat(GameState.boardRows) - (minWorldY / ts)))
        let gridRect = CGRect(x: gx0, y: gyTop, width: max(0, gx1 - gx0), height: max(0, gyBot - gyTop))

        var threats: [EdgeThreatIndicator] = []
        if showEdgeThreats {
            for sEntity in gameState.sentinels {
                let wp = worldPoint(for: sEntity.pos)
                if wp.x >= minWorldX && wp.x <= maxWorldX && wp.y >= minWorldY && wp.y <= maxWorldY {
                    continue
                }
                let dist = sEntity.pos.chebyshevDistance(to: gameState.playerPos)
                if dist <= 22 {
                    let ang = atan2(Double(wp.y - camNode.position.y), Double(wp.x - camNode.position.x))
                    let urgency = max(0.32, 1.0 - Double(dist) / 22.0)
                    threats.append(EdgeThreatIndicator(id: sEntity.id, angle: ang, urgency: urgency))
                }
            }
        }

        gameDelegate?.sceneDidUpdateViewport(gridRect: gridRect, edgeThreats: threats)
    }

    // MARK: - Free-Look / Map Scouting Camera Controls

    public func recenterCamera() {
        if isFreeLooking {
            isFreeLooking = false
            gameDelegate?.sceneDidUpdateHUD()
        }
    }

    public func panCameraToGrid(gx: CGFloat, gy: CGFloat) {
        let ts = Self.baseTileSize
        let boardW = CGFloat(GameState.boardCols) * ts
        let boardH = CGFloat(GameState.boardRows) * ts
        let wx = max(0, min(boardW, gx * ts))
        let wy = max(0, min(boardH, (CGFloat(GameState.boardRows) - gy) * ts))
        isFreeLooking = true
        camNode.position = CGPoint(x: wx, y: wy)
        publishViewportMetrics()
        gameDelegate?.sceneDidUpdateHUD()
    }

    private func panCameraBy(dxWorld: CGFloat, dyWorld: CGFloat) {
        let ts = Self.baseTileSize
        let boardW = CGFloat(GameState.boardCols) * ts
        let boardH = CGFloat(GameState.boardRows) * ts
        isFreeLooking = true
        let nx = max(0, min(boardW, camNode.position.x + dxWorld))
        let ny = max(0, min(boardH, camNode.position.y + dyWorld))
        camNode.position = CGPoint(x: nx, y: ny)
        publishViewportMetrics()
        gameDelegate?.sceneDidUpdateHUD()
    }

    // MARK: - Player Input (Mouse Drag-to-Look, Click-to-Move & Keyboard)

    public override func mouseMoved(with event: NSEvent) {
        let pt = event.location(in: self)
        let tile = gridPos(for: pt)
        if tile != hoverTile {
            hoverTile = tile
            rebuildMovementPad()
        }
    }

    public override func mouseDown(with event: NSEvent) {
        if isWaitingLoop {
            isWaitingLoop = false
        }
        dragStartWinPt = event.locationInWindow
        dragStartCamPt = camNode.position
        didDragPan = false
    }

    public override func mouseDragged(with event: NSEvent) {
        guard let start = dragStartWinPt else { return }
        let cur = event.locationInWindow
        let dx = cur.x - start.x
        let dy = cur.y - start.y
        if !didDragPan && hypot(dx, dy) > 8.0 {
            didDragPan = true
            isFreeLooking = true
            gameDelegate?.sceneDidUpdateHUD()
        }
        if didDragPan {
            let s = camNode.xScale
            let ts = Self.baseTileSize
            let boardW = CGFloat(GameState.boardCols) * ts
            let boardH = CGFloat(GameState.boardRows) * ts
            let nx = max(0, min(boardW, dragStartCamPt.x - dx * s))
            let ny = max(0, min(boardH, dragStartCamPt.y - dy * s))
            camNode.position = CGPoint(x: nx, y: ny)
            publishViewportMetrics()
        }
    }

    public override func mouseUp(with event: NSEvent) {
        defer {
            dragStartWinPt = nil
            didDragPan = false
        }
        if didDragPan { return }
        guard !isAnimatingTurn && !gameState.isGameOver && !gameState.isLevelComplete else { return }

        let pt = event.location(in: self)
        guard let clicked = gridPos(for: pt) else { return }

        // While scouting the map, prevent accidental blind moves far away:
        // clicking one of the 8 tiles around the Spaceman moves him; clicking elsewhere recenters safely!
        if isFreeLooking {
            if clicked.chebyshevDistance(to: gameState.playerPos) <= 1 {
                recenterCamera()
                if clicked == gameState.playerPos {
                    triggerStep(dx: 0, dy: 0)
                } else {
                    triggerStep(dx: clicked.x - gameState.playerPos.x, dy: clicked.y - gameState.playerPos.y)
                }
            } else {
                recenterCamera()
            }
            return
        }

        if clicked == gameState.playerPos {
            triggerStep(dx: 0, dy: 0)
        } else {
            let dx = clicked.x == gameState.playerPos.x ? 0 : (clicked.x > gameState.playerPos.x ? 1 : -1)
            let dy = clicked.y == gameState.playerPos.y ? 0 : (clicked.y > gameState.playerPos.y ? 1 : -1)
            triggerStep(dx: dx, dy: dy)
        }
    }

    public override func keyDown(with event: NSEvent) {
        handleKeyEvent(event)
    }

    public func handleKeyEvent(_ event: NSEvent) {
        let keyCode = event.keyCode
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let isShift = event.modifierFlags.contains(.shift)

        // Allow Enter/Return to warp to next planet when level cleared, or restart on Game Over
        if keyCode == 36 || keyCode == 76 {
            if gameState.isLevelComplete {
                advanceLevelWithWarp()
                return
            } else if gameState.isGameOver {
                restartGame()
                return
            }
        }

        // Esc or H or Home recenters camera from Free-Look scouting
        if keyCode == 53 || keyCode == 115 || chars == "h" {
            recenterCamera()
            return
        }

        if isWaitingLoop {
            isWaitingLoop = false
            return
        }

        // Shift + Arrow keys pans camera around the 50x50 map without moving the Spaceman!
        let panStep = Self.baseTileSize * 4.0
        if isShift {
            switch keyCode {
            case 126: panCameraBy(dxWorld: 0, dyWorld: panStep); return
            case 125: panCameraBy(dxWorld: 0, dyWorld: -panStep); return
            case 123: panCameraBy(dxWorld: -panStep, dyWorld: 0); return
            case 124: panCameraBy(dxWorld: panStep, dyWorld: 0); return
            default: break
            }
        }

        // Arrow keys (orthogonal)
        switch keyCode {
        case 126: triggerStep(dx: 0, dy: -1); return  // Up
        case 125: triggerStep(dx: 0, dy: 1); return   // Down
        case 123: triggerStep(dx: -1, dy: 0); return  // Left
        case 124: triggerStep(dx: 1, dy: 0); return   // Right
        case 49:  triggerJetpackJump(); return        // Space
        default: break
        }

        switch chars {
        case "q", "7": triggerStep(dx: -1, dy: -1)
        case "w", "8": triggerStep(dx: 0, dy: -1)
        case "e", "9": triggerStep(dx: 1, dy: -1)
        case "a", "4": triggerStep(dx: -1, dy: 0)
        case "s", "5", ".": triggerStep(dx: 0, dy: 0)
        case "d", "6": triggerStep(dx: 1, dy: 0)
        case "z", "1": triggerStep(dx: -1, dy: 1)
        case "x", "2": triggerStep(dx: 0, dy: 1)
        case "c", "3": triggerStep(dx: 1, dy: 1)
        case "t", "0": triggerJetpackJump()
        case "b", "f": triggerEMPBlast()
        case "l", "+": triggerWaitLoop()
        case "r":      restartGame()
        case "=":      zoomTilePixels = min(82, zoomTilePixels + 6); gameDelegate?.sceneDidUpdateHUD()
        case "-":      zoomTilePixels = max(48, zoomTilePixels - 6); gameDelegate?.sceneDidUpdateHUD()
        default: break
        }
    }

    // MARK: - Public Game Actions

    public func triggerStep(dx: Int, dy: Int) {
        guard !isAnimatingTurn && !gameState.isGameOver && !gameState.isLevelComplete else { return }
        recenterCamera()
        let outcome = gameState.performStep(dx: dx, dy: dy)
        guard outcome.didAct else { return }
        SoundEngine.shared.play(.step)
        animateTurnOutcome(outcome)
    }

    public func triggerEMPBlast() {
        guard !isAnimatingTurn && !gameState.isGameOver && !gameState.isLevelComplete else { return }
        recenterCamera()
        guard gameState.empCharges > 0 else {
            gameDelegate?.sceneDidTriggerStatusMessage("No EMP charges remaining!", isWarning: true)
            return
        }
        let outcome = gameState.performEMPBlast()
        guard outcome.didAct else { return }
        SoundEngine.shared.play(.emp)
        animateTurnOutcome(outcome)
    }

    public func triggerJetpackJump() {
        guard !isAnimatingTurn && !gameState.isGameOver && !gameState.isLevelComplete else { return }
        recenterCamera()
        guard gameState.jetpackCharges > 0 else {
            gameDelegate?.sceneDidTriggerStatusMessage("No Jetpack fuel! Find a blue Deuterium plant.", isWarning: true)
            return
        }
        let outcome = gameState.performJetpackJump()
        guard outcome.didAct else { return }
        SoundEngine.shared.play(.jetpack)
        animateTurnOutcome(outcome)
    }

    public func triggerWaitLoop() {
        guard !isAnimatingTurn && !gameState.isGameOver && !gameState.isLevelComplete else { return }
        recenterCamera()
        if gameState.mode == .hybrid && !gameState.isSafeToWaitOneTurn() {
            gameDelegate?.sceneDidTriggerStatusMessage("Sentinel adjacent — unsafe to Wait!", isWarning: true)
            return
        }
        isWaitingLoop = true
        waitTimer = 0
    }

    public func advanceLevelWithWarp() {
        guard gameState.isLevelComplete else { return }
        SoundEngine.shared.play(.levelWarp)
        gameState.advanceToNextLevel()
        rebuildLevelVisuals(snapCamera: true)
        let biome = BiomeCatalog.biome(forLevel: gameState.level)
        gameDelegate?.sceneDidTriggerStatusMessage("Warped to \(biome.planetName) — \(biome.biomeTitle)", isWarning: false)
    }

    public func restartGame(mode: GameMode? = nil) {
        isWaitingLoop = false
        isAnimatingTurn = false
        gameState.startNewGame(mode: mode)
        rebuildLevelVisuals(snapCamera: true)
    }

    // MARK: - Turn Animation Pipeline

    private func animateTurnOutcome(_ outcome: TurnOutcome) {
        isAnimatingTurn = true
        movePadLayer.removeAllChildren()
        updateHeroAppearance()

        let fromPt = worldPoint(for: outcome.playerFrom)
        let toPt = worldPoint(for: outcome.playerTo)

        if outcome.wasJetpack {
            // Animate Jetpack Lift-Off -> Arc Flight -> Touchdown -> Thrusters Off!
            jetFlameLeft.isHidden = false
            jetFlameRight.isHidden = false
            spawnJetpackTrajectoryArc(from: fromPt, to: toPt)

            let duration: TimeInterval = 0.54
            let arcHeight: CGFloat = 115.0
            let flyAction = SKAction.customAction(withDuration: duration) { [weak self] _, elapsed in
                guard let self = self else { return }
                let u = min(1.0, elapsed / duration)
                let ease = u < 0.5 ? 2 * u * u : 1 - pow(-2 * u + 2, 2) / 2
                let gx = fromPt.x + (toPt.x - fromPt.x) * ease
                let gy = fromPt.y + (toPt.y - fromPt.y) * ease
                let lift = sin(u * .pi) * arcHeight

                self.heroContainer.position = CGPoint(x: gx, y: gy)
                self.heroSprite.position = CGPoint(x: 0, y: -12 + lift)
                self.jetFlameLeft.position = CGPoint(x: -8, y: -6 + lift)
                self.jetFlameRight.position = CGPoint(x: 8, y: -6 + lift)
                let flicker = 0.85 + CGFloat(sin(elapsed * 55)) * 0.22
                self.jetFlameLeft.yScale = flicker
                self.jetFlameRight.yScale = flicker
                let shScale = max(0.42, 1.0 - (lift / arcHeight) * 0.52)
                self.heroShadow.setScale(shScale)
                self.heroShadow.alpha = shScale
            }

            heroContainer.run(flyAction) { [weak self] in
                guard let self = self else { return }
                self.jetFlameLeft.isHidden = true
                self.jetFlameRight.isHidden = true
                self.heroSprite.position = CGPoint(x: 0, y: -12)
                self.heroShadow.setScale(1.0)
                self.heroShadow.alpha = 1.0
                SoundEngine.shared.play(.land)
                self.spawnLandingShockRing(at: toPt)

                if outcome.jetpackFatalDirectHit {
                    self.spawnExplosion(at: toPt, color: NSColor.systemRed, count: 22)
                    self.finishTurnAnimation(outcome)
                } else {
                    self.animateSentinelsAndEffects(outcome)
                }
            }
        } else {
            // Regular 8-way step or EMP
            if let empPos = outcome.empCenter {
                spawnEMPWave(at: worldPoint(for: empPos))
                let destroyedSet = Set(outcome.empDestroyedPositions)
                // Immediately vaporize EMP-killed Sentinel nodes on impact
                for (id, node) in sentinelNodes {
                    if let gp = gridPos(for: node.position), destroyedSet.contains(gp) {
                        node.removeFromParent()
                        sentinelNodes.removeValue(forKey: id)
                        sentinelConeNodes[id]?.removeFromParent()
                        sentinelConeNodes.removeValue(forKey: id)
                    }
                }
                for dp in outcome.empDestroyedPositions {
                    spawnExplosion(at: worldPoint(for: dp), color: NSColor.systemCyan, count: 14)
                }
            }

            let stepDur: TimeInterval = (outcome.playerFrom == outcome.playerTo) ? 0.04 : 0.12
            let move = SKAction.move(to: toPt, duration: stepDur)
            move.timingMode = .easeOut
            heroContainer.run(move) { [weak self] in
                self?.animateSentinelsAndEffects(outcome)
            }
        }
    }

    private func animateSentinelsAndEffects(_ outcome: TurnOutcome) {
        if let picked = outcome.pickedUp {
            SoundEngine.shared.play(.pickup)
            let label: String
            if picked == .deuteriumPlant {
                label = "+Deuterium (\(gameState.jetpackCharges)/\(gameState.maxJetpackCharges) Jetpack)"
            } else {
                label = "+\(picked.rawValue)"
            }
            let col: NSColor = picked == .deuteriumPlant ? NSColor(calibratedRed: 0.42, green: 0.78, blue: 1.0, alpha: 1) : .systemCyan
            spawnFloatingText(label, at: worldPoint(for: outcome.playerTo), color: col)
        }

        // Slide all sentinels simultaneously toward their new destinations
        let moveDur: TimeInterval = outcome.sentinelMoves.isEmpty ? 0.04 : 0.15
        for rec in outcome.sentinelMoves {
            if let node = sentinelNodes[rec.id] {
                let targetPt = worldPoint(for: rec.to)
                if let sp = node.childNode(withName: "sprite") as? SKSpriteNode,
                   let tex = sentinelTextures[rec.facing] {
                    sp.texture = tex
                    let targetH = Self.baseTileSize * 1.06
                    let aspect = tex.size().width / max(1, tex.size().height)
                    sp.size = CGSize(width: targetH * aspect, height: targetH)
                }
                let act = SKAction.move(to: targetPt, duration: moveDur)
                act.timingMode = .easeOut
                node.run(act)

                if let cone = sentinelConeNodes[rec.id] {
                    cone.run(SKAction.group([
                        SKAction.move(to: targetPt, duration: moveDur),
                        SKAction.rotate(toAngle: CGFloat(rec.facing.spriteKitAngle), duration: moveDur * 0.7, shortestUnitArc: true)
                    ]))
                }
            }
        }

        run(SKAction.wait(forDuration: moveDur + 0.02)) { [weak self] in
            guard let self = self else { return }

            if !outcome.newDebrisPositions.isEmpty || !outcome.pileKillPositions.isEmpty {
                SoundEngine.shared.play(.crash)
                for p in outcome.newDebrisPositions {
                    self.spawnExplosion(at: self.worldPoint(for: p), color: .systemOrange, count: 18)
                }
                for p in outcome.pileKillPositions {
                    self.spawnExplosion(at: self.worldPoint(for: p), color: .systemYellow, count: 12)
                }
            }

            if !outcome.shieldBlockPositions.isEmpty {
                SoundEngine.shared.play(.shield)
                for p in outcome.shieldBlockPositions {
                    let pt = self.worldPoint(for: p)
                    self.spawnExplosion(at: pt, color: .systemCyan, count: 18)
                    self.spawnFloatingText("EXOSUIT SHIELD!", at: pt, color: .systemCyan)
                }
            }

            if !outcome.destroyedPickups.isEmpty {
                for p in outcome.destroyedPickups {
                    self.spawnFloatingText("PICKUP LOST", at: self.worldPoint(for: p), color: .systemRed)
                }
            }

            if outcome.pointsEarned > 0 && !outcome.levelCleared {
                self.spawnFloatingText("+\(outcome.pointsEarned)", at: self.worldPoint(for: outcome.playerTo), color: .systemYellow)
            }

            self.finishTurnAnimation(outcome)
        }
    }

    private func finishTurnAnimation(_ outcome: TurnOutcome) {
        syncEntitiesAfterTurn()
        updateHeroAppearance()

        if outcome.playerDied {
            isWaitingLoop = false
            SoundEngine.shared.play(.death)
            if outcome.usedExtraLife {
                gameDelegate?.sceneDidTriggerStatusMessage("Suit Core Activated! Restarting Level \(gameState.level)...", isWarning: true)
                gameDelegate?.sceneDidUpdateHUD()
                run(SKAction.wait(forDuration: 0.95)) { [weak self] in
                    guard let self = self else { return }
                    self.gameState.restartCurrentLevelAfterExtraLife()
                    self.rebuildLevelVisuals(snapCamera: true)
                }
                return
            }
        } else if outcome.levelCleared {
            isWaitingLoop = false
            SoundEngine.shared.play(.levelWarp)
        }

        isAnimatingTurn = false
        rebuildMovementPad()
        publishViewportMetrics()
        gameDelegate?.sceneDidUpdateHUD()
    }

    // MARK: - Visual Effects

    private func spawnJetpackTrajectoryArc(from: CGPoint, to: CGPoint) {
        let path = CGMutablePath()
        let steps = 24
        for i in 0...steps {
            let u = CGFloat(i) / CGFloat(steps)
            let x = from.x + (to.x - from.x) * u
            let y = from.y + (to.y - from.y) * u + sin(u * .pi) * 115.0
            i == 0 ? path.move(to: CGPoint(x: x, y: y)) : path.addLine(to: CGPoint(x: x, y: y))
        }
        let dashed = path.copy(dashingWithPhase: 0, lengths: [10, 7])
        let arc = SKShapeNode(path: dashed)
        arc.strokeColor = NSColor(calibratedRed: 0.49, green: 0.88, blue: 1.0, alpha: 0.85)
        arc.lineWidth = 2.6
        arc.glowWidth = 4.0
        fxLayer.addChild(arc)
        arc.run(SKAction.sequence([SKAction.wait(forDuration: 0.45), SKAction.fadeOut(withDuration: 0.3), SKAction.removeFromParent()]))
    }

    private func spawnLandingShockRing(at pt: CGPoint) {
        let ring = SKShapeNode(ellipseOf: CGSize(width: 24, height: 15))
        ring.position = pt
        ring.strokeColor = NSColor(calibratedRed: 0.72, green: 0.92, blue: 1.0, alpha: 0.95)
        ring.fillColor = .clear
        ring.lineWidth = 3.0
        ring.glowWidth = 4.0
        fxLayer.addChild(ring)
        ring.run(SKAction.sequence([
            SKAction.group([
                SKAction.scale(to: 4.5, duration: 0.32),
                SKAction.fadeOut(withDuration: 0.32)
            ]),
            SKAction.removeFromParent()
        ]))
    }

    private func spawnEMPWave(at pt: CGPoint) {
        let ring = SKShapeNode(circleOfRadius: 24)
        ring.position = pt
        ring.fillColor = NSColor(calibratedRed: 0.22, green: 0.76, blue: 1.0, alpha: 0.22)
        ring.strokeColor = NSColor(calibratedRed: 0.75, green: 0.95, blue: 1.0, alpha: 0.98)
        ring.lineWidth = 4.0
        ring.glowWidth = 10.0
        fxLayer.addChild(ring)
        ring.run(SKAction.sequence([
            SKAction.group([
                SKAction.scale(to: 5.2, duration: 0.38),
                SKAction.fadeOut(withDuration: 0.38)
            ]),
            SKAction.removeFromParent()
        ]))

        // Jagged electric arcs radiating across the 3x3 zone
        for k in 0..<8 {
            let ang = CGFloat(k) * (.pi / 4.0)
            let p = CGMutablePath()
            p.move(to: .zero)
            for s in 1...4 {
                let r = CGFloat(s) * 28.0
                let jitter = CGFloat.random(in: -0.18...0.18)
                p.addLine(to: CGPoint(x: cos(ang + jitter) * r, y: sin(ang + jitter) * r))
            }
            let bolt = SKShapeNode(path: p)
            bolt.position = pt
            bolt.strokeColor = NSColor(calibratedRed: 0.78, green: 0.96, blue: 1.0, alpha: 0.95)
            bolt.lineWidth = 2.2
            bolt.glowWidth = 5.0
            fxLayer.addChild(bolt)
            bolt.run(SKAction.sequence([SKAction.fadeOut(withDuration: 0.32), SKAction.removeFromParent()]))
        }
    }

    private func spawnExplosion(at pt: CGPoint, color: NSColor, count: Int) {
        for _ in 0..<count {
            let spark = SKShapeNode(circleOfRadius: CGFloat.random(in: 2.2...4.8))
            spark.fillColor = color
            spark.strokeColor = .clear
            spark.glowWidth = 3.0
            spark.position = pt
            fxLayer.addChild(spark)
            let ang = CGFloat.random(in: 0...(2 * .pi))
            let dist = CGFloat.random(in: 18...56)
            let dest = CGPoint(x: pt.x + cos(ang) * dist, y: pt.y + sin(ang) * dist)
            spark.run(SKAction.sequence([
                SKAction.group([
                    SKAction.move(to: dest, duration: 0.32),
                    SKAction.fadeOut(withDuration: 0.32),
                    SKAction.scale(to: 0.2, duration: 0.32)
                ]),
                SKAction.removeFromParent()
            ]))
        }
    }

    private func spawnFloatingText(_ text: String, at pt: CGPoint, color: NSColor) {
        let lbl = SKLabelNode(text: text)
        lbl.fontName = "Menlo-Bold"
        lbl.fontSize = 15
        lbl.fontColor = color
        lbl.position = CGPoint(x: pt.x, y: pt.y + 34)
        fxLayer.addChild(lbl)
        lbl.run(SKAction.sequence([
            SKAction.group([
                SKAction.moveBy(x: 0, y: 34, duration: 0.72),
                SKAction.fadeOut(withDuration: 0.72)
            ]),
            SKAction.removeFromParent()
        ]))
    }

    // MARK: - 60 FPS Frame Loop (Smooth Camera Glide, Sentinel Hover, Wait Loop)

    public override func update(_ currentTime: TimeInterval) {
        let dt = lastUpdateTime == 0 ? 0.016 : min(0.05, currentTime - lastUpdateTime)
        lastUpdateTime = currentTime
        elapsedTime += dt

        // Smooth camera follow centered on hero unless user is Free-Looking / scouting the map
        if !isFreeLooking {
            let targetCam = heroContainer.position
            let lerp = CGFloat(min(1.0, dt * 8.5))
            let newX = camNode.position.x + (targetCam.x - camNode.position.x) * lerp
            let newY = camNode.position.y + (targetCam.y - camNode.position.y) * lerp
            let moved = hypot(newX - camNode.position.x, newY - camNode.position.y) > 0.25
            camNode.position = CGPoint(x: newX, y: newY)
            if moved {
                publishViewportMetrics()
            }
        }

        // Subtle Sentinel hover bobbing
        for s in gameState.sentinels {
            if let node = sentinelNodes[s.id], let sp = node.childNode(withName: "sprite") {
                sp.position.y = 8.0 + CGFloat(sin(elapsedTime * 3.2 + s.phase) * 4.0)
            }
        }

        // Subtle Pickup float & Shield pulse
        for (idx, pk) in gameState.pickups.enumerated() {
            if let node = pickupNodes[pk.id], let sp = node.childNode(withName: "icon") {
                sp.position.y = 6.0 + CGFloat(sin(elapsedTime * 3.4 + Double(idx)) * 4.5)
            }
        }
        if !shieldNode.isHidden {
            let pulse = 0.88 + CGFloat(sin(elapsedTime * 4.0)) * 0.12
            shieldNode.alpha = pulse
        }

        // Wait / Last Stand auto-step loop
        if isWaitingLoop && !isAnimatingTurn {
            waitTimer += dt
            if waitTimer >= 0.17 {
                waitTimer = 0
                if gameState.isGameOver || gameState.isLevelComplete {
                    isWaitingLoop = false
                } else if gameState.mode == .hybrid && !gameState.isSafeToWaitOneTurn() {
                    isWaitingLoop = false
                    gameDelegate?.sceneDidTriggerStatusMessage("Wait paused — Sentinel adjacent!", isWarning: false)
                } else {
                    triggerStep(dx: 0, dy: 0)
                }
            }
        }
    }
}
