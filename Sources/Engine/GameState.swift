import Foundation

public struct GridPos: Hashable, Equatable, Codable, Sendable {
    public var x: Int
    public var y: Int

    public init(_ x: Int, _ y: Int) {
        self.x = x
        self.y = y
    }

    public func chebyshevDistance(to other: GridPos) -> Int {
        max(abs(x - other.x), abs(y - other.y))
    }
}

public enum Direction8: Int, CaseIterable, Codable, Sendable {
    case n = 0, ne, e, se, s, sw, w, nw

    public var dx: Int {
        switch self {
        case .n, .s: return 0
        case .ne, .e, .se: return 1
        case .nw, .w, .sw: return -1
        }
    }

    public var dy: Int {
        switch self {
        case .e, .w: return 0
        case .n, .ne, .nw: return -1
        case .s, .se, .sw: return 1
        }
    }

    public var label: String {
        switch self {
        case .n: return "N"
        case .ne: return "NE"
        case .e: return "E"
        case .se: return "SE"
        case .s: return "S"
        case .sw: return "SW"
        case .w: return "W"
        case .nw: return "NW"
        }
    }

    /// Angle in radians in SpriteKit coordinates (0 = East, +pi/2 = North, -pi/2 = South)
    public var spriteKitAngle: Double {
        atan2(Double(-dy), Double(dx))
    }

    public static func from(dx: Int, dy: Int) -> Direction8? {
        let sx = dx == 0 ? 0 : (dx > 0 ? 1 : -1)
        let sy = dy == 0 ? 0 : (dy > 0 ? 1 : -1)
        return Direction8.allCases.first { $0.dx == sx && $0.dy == sy }
    }

    public static func nearest(dx: Double, dy: Double) -> Direction8 {
        let ang = atan2(dy, dx)
        var best: Direction8 = .s
        var bestDiff = Double.greatestFiniteMagnitude
        for d in Direction8.allCases {
            let da = atan2(Double(d.dy), Double(d.dx))
            let diff = abs(atan2(sin(ang - da), cos(ang - da)))
            if diff < bestDiff {
                bestDiff = diff
                best = d
            }
        }
        return best
    }
}

public enum GameMode: String, CaseIterable, Codable, Sendable {
    case hybrid = "Hybrid"
    case classic = "Classic"
}

public enum PickupKind: String, CaseIterable, Codable, Sendable {
    case shield = "Exosuit Shield"
    case emp = "EMP Core"
    case extraLife = "Suit Core"
    case deuteriumPlant = "Deuterium Plant"
}

public struct SentinelEntity: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var pos: GridPos
    public var facing: Direction8
    public var phase: Double

    public init(id: UUID = UUID(), pos: GridPos, facing: Direction8 = .s, phase: Double = 0) {
        self.id = id
        self.pos = pos
        self.facing = facing
        self.phase = phase
    }
}

public struct DebrisEntity: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var pos: GridPos
    public var seed: Int

    public init(id: UUID = UUID(), pos: GridPos, seed: Int) {
        self.id = id
        self.pos = pos
        self.seed = seed
    }
}

public struct PickupEntity: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var pos: GridPos
    public var kind: PickupKind

    public init(id: UUID = UUID(), pos: GridPos, kind: PickupKind) {
        self.id = id
        self.pos = pos
        self.kind = kind
    }
}

public struct SentinelMoveRecord: Sendable {
    public let id: UUID
    public let from: GridPos
    public let to: GridPos
    public let facing: Direction8
}

public struct TurnOutcome: Sendable {
    public var didAct: Bool = false
    public var playerFrom: GridPos
    public var playerTo: GridPos
    public var wasJetpack: Bool = false
    public var jetpackFatalDirectHit: Bool = false
    public var empCenter: GridPos? = nil
    public var empDestroyedPositions: [GridPos] = []
    public var sentinelMoves: [SentinelMoveRecord] = []
    public var newDebrisPositions: [GridPos] = []
    public var pileKillPositions: [GridPos] = []
    public var shieldBlockPositions: [GridPos] = []
    public var pickedUp: PickupKind? = nil
    public var destroyedPickups: [GridPos] = []
    public var pointsEarned: Int = 0
    public var levelCleared: Bool = false
    public var playerDied: Bool = false
    public var usedExtraLife: Bool = false
    public var deathReason: String? = nil

    public init(playerPos: GridPos) {
        self.playerFrom = playerPos
        self.playerTo = playerPos
    }
}

public final class GameState {
    public static let boardCols = 50
    public static let boardRows = 50
    public static let jetpackMinDistance = 2
    public static let jetpackMaxDistance = 15
    public static let jetpackMaxEarly = 3
    public static let jetpackMaxLate = 2
    public static let jetpackReductionLevel = 5

    public var maxJetpackCharges: Int {
        Self.maxJetpackCharges(forLevel: level)
    }

    public static func maxJetpackCharges(forLevel lvl: Int) -> Int {
        lvl >= jetpackReductionLevel ? jetpackMaxLate : jetpackMaxEarly
    }

    public private(set) var mode: GameMode
    public private(set) var level: Int = 1
    public private(set) var score: Int = 0
    public private(set) var highScoreHybrid: Int = 0
    public private(set) var highScoreClassic: Int = 0

    public private(set) var playerPos: GridPos = GridPos(25, 25)
    public private(set) var playerFacing: Direction8 = .se

    public private(set) var sentinels: [SentinelEntity] = []
    public private(set) var debris: [DebrisEntity] = []
    public private(set) var pickups: [PickupEntity] = []

    public private(set) var jetpackCharges: Int = 3
    public private(set) var empCharges: Int = 1
    public private(set) var shieldCharges: Int = 0
    public private(set) var extraLives: Int = 0

    public private(set) var isGameOver: Bool = false
    public private(set) var isLevelComplete: Bool = false
    public private(set) var lastDeathReason: String? = nil
    public private(set) var turnCount: Int = 0

    private var debrisSeedCounter: Int = 1
    private let highScoreKeyHybrid = "NMSSentinels.HighScore.Hybrid"
    private let highScoreKeyClassic = "NMSSentinels.HighScore.Classic"
    private let persistHighScores: Bool

    public var currentHighScore: Int {
        mode == .hybrid ? highScoreHybrid : highScoreClassic
    }

    public var sectorLabel: String {
        let colIndex = min(9, max(0, playerPos.x / 5))
        let rowIndex = min(9, max(0, playerPos.y / 5))
        let letter = String(UnicodeScalar(65 + colIndex)!)
        return "\(letter)\(rowIndex + 1)"
    }

    public init(mode: GameMode = .hybrid, persistHighScores: Bool = true) {
        self.mode = mode
        self.persistHighScores = persistHighScores
        if persistHighScores {
            self.highScoreHybrid = UserDefaults.standard.integer(forKey: highScoreKeyHybrid)
            self.highScoreClassic = UserDefaults.standard.integer(forKey: highScoreKeyClassic)
        }
        startNewGame(mode: mode)
    }

    public func startNewGame(mode newMode: GameMode? = nil) {
        if let newMode = newMode {
            self.mode = newMode
        }
        level = 1
        score = 0
        jetpackCharges = Self.maxJetpackCharges(forLevel: 1)
        empCharges = 1
        shieldCharges = 0
        extraLives = 0
        isGameOver = false
        isLevelComplete = false
        lastDeathReason = nil
        turnCount = 0
        setupLevel(level: 1, carryOverResources: false)
    }

    public func advanceToNextLevel() {
        guard isLevelComplete && !isGameOver else { return }
        level += 1
        isLevelComplete = false
        setupLevel(level: level, carryOverResources: mode == .hybrid)
    }

    public func restartCurrentLevelAfterExtraLife() {
        isGameOver = false
        isLevelComplete = false
        lastDeathReason = nil
        setupLevel(level: level, carryOverResources: true)
    }

    public func setupLevel(level lvl: Int, carryOverResources: Bool) {
        self.level = lvl
        self.playerPos = GridPos(Self.boardCols / 2, Self.boardRows / 2)
        self.playerFacing = .se
        self.sentinels.removeAll()
        self.debris.removeAll()
        self.pickups.removeAll()
        self.isLevelComplete = false
        self.isGameOver = false
        self.lastDeathReason = nil

        let jetCap = Self.maxJetpackCharges(forLevel: lvl)
        if mode == .classic {
            jetpackCharges = jetCap
            empCharges = 1
            shieldCharges = 0
            extraLives = 0
        } else {
            if !carryOverResources {
                jetpackCharges = jetCap
                empCharges = 1
                shieldCharges = 0
                extraLives = 0
            } else {
                // Refill Jetpack to the level cap (max 3 on L1-4, max 2 on L5+) and never exceed cap
                jetpackCharges = jetCap
                if empCharges < 1 { empCharges = 1 }
            }
        }

        var occupied = Set<GridPos>([playerPos])
        let sentinelCount = min(140, 12 + 5 * (lvl - 1))

        // Place at least 5 sentinels within near-viewport range (dist 5..9) so Turn 1 feels immediately tense
        let nearCount = min(sentinelCount, 5 + min(4, lvl - 1))
        var placed = 0
        var attempts = 0
        while placed < nearCount && attempts < 2000 {
            attempts += 1
            let rx = Int.random(in: max(0, playerPos.x - 9)...min(Self.boardCols - 1, playerPos.x + 9))
            let ry = Int.random(in: max(0, playerPos.y - 9)...min(Self.boardRows - 1, playerPos.y + 9))
            let p = GridPos(rx, ry)
            if p.chebyshevDistance(to: playerPos) >= 5 && !occupied.contains(p) {
                occupied.insert(p)
                let facing = Direction8.from(dx: playerPos.x - p.x, dy: playerPos.y - p.y) ?? .s
                sentinels.append(SentinelEntity(pos: p, facing: facing, phase: Double.random(in: 0...(2 * .pi))))
                placed += 1
            }
        }

        // Distribute remaining Sentinels across the entire 50x50 planetary surface
        attempts = 0
        while placed < sentinelCount && attempts < 10000 {
            attempts += 1
            let p = GridPos(Int.random(in: 0..<Self.boardCols), Int.random(in: 0..<Self.boardRows))
            if p.chebyshevDistance(to: playerPos) >= 5 && !occupied.contains(p) {
                occupied.insert(p)
                let facing = Direction8.from(dx: playerPos.x - p.x, dy: playerPos.y - p.y) ?? .s
                sentinels.append(SentinelEntity(pos: p, facing: facing, phase: Double.random(in: 0...(2 * .pi))))
                placed += 1
            }
        }

        // Spawn glowing blue Deuterium-rich plants (+1 Jetpack) in both modes, plus Hybrid pickups
        var kindsToSpawn: [PickupKind] = [.deuteriumPlant, .deuteriumPlant]
        if mode == .hybrid {
            kindsToSpawn.append(.deuteriumPlant)
            kindsToSpawn.append(contentsOf: [.shield, .emp])
            if lvl >= 2 { kindsToSpawn.append(.emp) }
            if lvl % 2 == 0 { kindsToSpawn.append(.extraLife) }
            if lvl >= 3 { kindsToSpawn.append(.shield) }
        }

        for (idx, kind) in kindsToSpawn.enumerated() {
            for _ in 0..<400 {
                // Place the first Deuterium plant near the starting zone so players spot it right away
                let p: GridPos
                if idx == 0 {
                    let rx = Int.random(in: max(2, playerPos.x - 10)...min(Self.boardCols - 3, playerPos.x + 10))
                    let ry = Int.random(in: max(2, playerPos.y - 10)...min(Self.boardRows - 3, playerPos.y + 10))
                    p = GridPos(rx, ry)
                } else {
                    p = GridPos(Int.random(in: 3..<(Self.boardCols - 3)), Int.random(in: 3..<(Self.boardRows - 3)))
                }
                if p.chebyshevDistance(to: playerPos) >= 3 && !occupied.contains(p) {
                    occupied.insert(p)
                    pickups.append(PickupEntity(pos: p, kind: kind))
                    break
                }
            }
        }
    }

    // MARK: - Test Injection Helpers

    public func configureCustomBoard(
        mode: GameMode,
        level: Int = 1,
        player: GridPos,
        sentinels: [GridPos],
        debris: [GridPos] = [],
        pickups: [(GridPos, PickupKind)] = [],
        jetpackCharges: Int = 3,
        empCharges: Int = 1,
        shieldCharges: Int = 0,
        extraLives: Int = 0
    ) {
        self.mode = mode
        self.level = level
        self.playerPos = player
        self.playerFacing = .se
        self.sentinels = sentinels.map {
            let f = Direction8.from(dx: player.x - $0.x, dy: player.y - $0.y) ?? .s
            return SentinelEntity(pos: $0, facing: f)
        }
        self.debris = debris.enumerated().map { DebrisEntity(pos: $0.element, seed: $0.offset + 1) }
        self.pickups = pickups.map { PickupEntity(pos: $0.0, kind: $0.1) }
        self.jetpackCharges = min(Self.maxJetpackCharges(forLevel: level), jetpackCharges)
        self.empCharges = empCharges
        self.shieldCharges = shieldCharges
        self.extraLives = extraLives
        self.isGameOver = false
        self.isLevelComplete = false
        self.lastDeathReason = nil
    }

    // MARK: - Queries

    public func isInsideBoard(_ p: GridPos) -> Bool {
        p.x >= 0 && p.x < Self.boardCols && p.y >= 0 && p.y < Self.boardRows
    }

    public func hasDebris(at p: GridPos) -> Bool {
        debris.contains { $0.pos == p }
    }

    public func hasSentinel(at p: GridPos) -> Bool {
        sentinels.contains { $0.pos == p }
    }

    /// True if standing still for 1 more turn will NOT immediately allow any Sentinel to reach playerPos.
    public func isSafeToWaitOneTurn() -> Bool {
        guard !isGameOver && !isLevelComplete && !sentinels.isEmpty else { return false }
        for s in sentinels {
            if s.pos.chebyshevDistance(to: playerPos) <= 1 {
                return false
            }
        }
        return true
    }

    // MARK: - Player Actions

    /// Move 1 tile in one of the 8 directions (or pass dx=0, dy=0 to wait 1 turn).
    @discardableResult
    public func performStep(dx: Int, dy: Int) -> TurnOutcome {
        var outcome = TurnOutcome(playerPos: playerPos)
        guard !isGameOver && !isLevelComplete else { return outcome }

        let sx = dx == 0 ? 0 : (dx > 0 ? 1 : -1)
        let sy = dy == 0 ? 0 : (dy > 0 ? 1 : -1)
        let target = GridPos(playerPos.x + sx, playerPos.y + sy)

        guard isInsideBoard(target) else { return outcome }
        // Solid Debris Canisters block walking straight into them so accidental misclicks don't instakill
        if (sx != 0 || sy != 0) && hasDebris(at: target) {
            return outcome
        }

        if let dir = Direction8.from(dx: sx, dy: sy) {
            playerFacing = dir
        }

        playerPos = target
        outcome.didAct = true
        outcome.playerTo = target
        turnCount += 1

        // Stepping directly into a Sentinel's square
        if hasSentinel(at: target) {
            if mode == .hybrid && shieldCharges > 0 {
                shieldCharges -= 1
                sentinels.removeAll { $0.pos == target }
                outcome.shieldBlockPositions.append(target)
                addPoints(1, to: &outcome)
            } else {
                applyPlayerDeath(reason: "Collided with a Sentinel drone.", outcome: &outcome)
                return outcome
            }
        }

        collectPickupIfPresent(at: target, outcome: &outcome)
        resolveSentinelTurn(outcome: &outcome)
        return outcome
    }

    /// Fire EMP Blast: destroys all Sentinels within Chebyshev distance 1 of the Spaceman.
    @discardableResult
    public func performEMPBlast() -> TurnOutcome {
        var outcome = TurnOutcome(playerPos: playerPos)
        guard !isGameOver && !isLevelComplete && empCharges > 0 else { return outcome }

        empCharges -= 1
        turnCount += 1
        outcome.didAct = true
        outcome.empCenter = playerPos

        var survivors: [SentinelEntity] = []
        var destroyedPositions: [GridPos] = []

        for s in sentinels {
            if s.pos.chebyshevDistance(to: playerPos) <= 1 {
                destroyedPositions.append(s.pos)
            } else {
                survivors.append(s)
            }
        }

        sentinels = survivors
        outcome.empDestroyedPositions = destroyedPositions

        if !destroyedPositions.isEmpty {
            addPoints(destroyedPositions.count, to: &outcome)
            // In Hybrid mode, EMP-fried Sentinels become Debris Canisters (classic Bomb rule);
            // in Classic mode, EMP acts like the Sonic Screwdriver and vaporizes them cleanly.
            if mode == .hybrid {
                for p in destroyedPositions {
                    if !hasDebris(at: p) {
                        debrisSeedCounter += 1
                        debris.append(DebrisEntity(pos: p, seed: debrisSeedCounter))
                        outcome.newDebrisPositions.append(p)
                    }
                }
            }
        }

        resolveSentinelTurn(outcome: &outcome)
        return outcome
    }

    /// Random Jetpack Jump limited to 2..15 squares away, consuming 1 Jetpack charge (3/level + Deuterium plants).
    /// Landing directly on a Sentinel or Debris Canister kills you immediately!
    @discardableResult
    public func performJetpackJump(forcedDestination: GridPos? = nil) -> TurnOutcome {
        var outcome = TurnOutcome(playerPos: playerPos)
        guard !isGameOver && !isLevelComplete && jetpackCharges > 0 else { return outcome }

        var dest: GridPos
        if let forced = forcedDestination, isInsideBoard(forced) {
            dest = forced
        } else {
            let minX = max(0, playerPos.x - Self.jetpackMaxDistance)
            let maxX = min(Self.boardCols - 1, playerPos.x + Self.jetpackMaxDistance)
            let minY = max(0, playerPos.y - Self.jetpackMaxDistance)
            let maxY = min(Self.boardRows - 1, playerPos.y + Self.jetpackMaxDistance)
            repeat {
                dest = GridPos(Int.random(in: minX...maxX), Int.random(in: minY...maxY))
            } while dest.chebyshevDistance(to: playerPos) < Self.jetpackMinDistance
        }

        jetpackCharges -= 1
        playerFacing = Direction8.nearest(dx: Double(dest.x - playerPos.x), dy: Double(dest.y - playerPos.y))
        playerPos = dest
        turnCount += 1
        outcome.didAct = true
        outcome.wasJetpack = true
        outcome.playerTo = dest

        // Landing directly on a Sentinel or Debris Canister is always fatal!
        if hasSentinel(at: dest) {
            outcome.jetpackFatalDirectHit = true
            applyPlayerDeath(reason: "Jetpack landed directly on a Sentinel!", outcome: &outcome)
            return outcome
        }
        if hasDebris(at: dest) {
            outcome.jetpackFatalDirectHit = true
            applyPlayerDeath(reason: "Jetpack crashed into a Debris Canister!", outcome: &outcome)
            return outcome
        }

        collectPickupIfPresent(at: dest, outcome: &outcome)
        resolveSentinelTurn(outcome: &outcome)
        return outcome
    }

    // MARK: - Sentinel Pursuit & Collision Resolution

    private func collectPickupIfPresent(at pos: GridPos, outcome: inout TurnOutcome) {
        if let idx = pickups.firstIndex(where: { $0.pos == pos }) {
            let item = pickups.remove(at: idx)
            outcome.pickedUp = item.kind
            switch item.kind {
            case .shield:
                shieldCharges += 1
            case .emp:
                empCharges += 1
            case .extraLife:
                extraLives += 1
            case .deuteriumPlant:
                jetpackCharges = min(maxJetpackCharges, jetpackCharges + 1)
            }
        }
    }

    private func resolveSentinelTurn(outcome: inout TurnOutcome) {
        // Check if level already cleared (e.g., EMP wiped the last Sentinel)
        if sentinels.isEmpty {
            finishLevel(outcome: &outcome)
            return
        }

        let existingDebrisSet = Set(debris.map(\.pos))
        var destinationBuckets: [GridPos: [SentinelEntity]] = [:]

        // 1. Every surviving Sentinel steps simultaneously 1 tile straight toward playerPos
        for s in sentinels {
            let dx = playerPos.x == s.pos.x ? 0 : (playerPos.x > s.pos.x ? 1 : -1)
            let dy = playerPos.y == s.pos.y ? 0 : (playerPos.y > s.pos.y ? 1 : -1)
            let nextPos = GridPos(s.pos.x + dx, s.pos.y + dy)
            let facing = Direction8.from(dx: dx, dy: dy) ?? s.facing
            outcome.sentinelMoves.append(SentinelMoveRecord(id: s.id, from: s.pos, to: nextPos, facing: facing))
            var moved = s
            moved.pos = nextPos
            moved.facing = facing
            destinationBuckets[nextPos, default: []].append(moved)
        }

        var survivingSentinels: [SentinelEntity] = []
        var sentinelsHittingPlayer: [SentinelEntity] = []

        // 2. Resolve collisions per destination cell
        for (pos, group) in destinationBuckets {
            if pos == playerPos {
                sentinelsHittingPlayer.append(contentsOf: group)
                continue
            }

            // Hit an existing Debris Canister -> all destroyed
            if existingDebrisSet.contains(pos) {
                outcome.pileKillPositions.append(pos)
                addPoints(group.count, to: &outcome)
                continue
            }

            // 2 or more Sentinels collided on the same square -> form a new Debris Canister!
            if group.count >= 2 {
                debrisSeedCounter += 1
                debris.append(DebrisEntity(pos: pos, seed: debrisSeedCounter))
                outcome.newDebrisPositions.append(pos)

                // Destroy any pickup sitting on the crash site
                if let pIdx = pickups.firstIndex(where: { $0.pos == pos }) {
                    pickups.remove(at: pIdx)
                    outcome.destroyedPickups.append(pos)
                }

                if mode == .hybrid {
                    if group.count == 2 {
                        addPoints(3, to: &outcome)
                    } else {
                        addPoints(5 + (group.count - 3) * 2, to: &outcome)
                    }
                } else {
                    addPoints(group.count, to: &outcome)
                }
                continue
            }

            // Single surviving Sentinel on open tile
            let survivor = group[0]
            survivingSentinels.append(survivor)

            // Sentinels eat/destroy pickups (including Deuterium plants) they land on!
            if let pIdx = pickups.firstIndex(where: { $0.pos == pos }) {
                pickups.remove(at: pIdx)
                outcome.destroyedPickups.append(pos)
            }
        }

        sentinels = survivingSentinels

        // 3. Resolve any Sentinels that reached the Spaceman's square
        if !sentinelsHittingPlayer.isEmpty {
            if mode == .hybrid && shieldCharges > 0 {
                // Exosuit Shield activates automatically, destroying touching Sentinel(s) without creating a pile
                shieldCharges -= 1
                outcome.shieldBlockPositions.append(playerPos)
                addPoints(sentinelsHittingPlayer.count, to: &outcome)
            } else {
                // Keep touching sentinels visible on player tile for death visual
                sentinels.append(contentsOf: sentinelsHittingPlayer)
                applyPlayerDeath(reason: "Intercepted by a Sentinel drone.", outcome: &outcome)
                return
            }
        }

        // 4. Check win condition for the current planet level
        if sentinels.isEmpty {
            finishLevel(outcome: &outcome)
        }
    }

    private func addPoints(_ pts: Int, to outcome: inout TurnOutcome) {
        score += pts
        outcome.pointsEarned += pts
        updateHighScoreIfNeeded()
    }

    private func finishLevel(outcome: inout TurnOutcome) {
        isLevelComplete = true
        outcome.levelCleared = true
        if mode == .hybrid {
            addPoints(level * 10, to: &outcome)
        }
        updateHighScoreIfNeeded()
    }

    private func applyPlayerDeath(reason: String, outcome: inout TurnOutcome) {
        outcome.playerDied = true
        outcome.deathReason = reason
        lastDeathReason = reason
        updateHighScoreIfNeeded()

        if mode == .hybrid && extraLives > 0 {
            extraLives -= 1
            outcome.usedExtraLife = true
            isGameOver = false
        } else {
            isGameOver = true
        }
    }

    private func updateHighScoreIfNeeded() {
        if mode == .hybrid {
            if score > highScoreHybrid {
                highScoreHybrid = score
                if persistHighScores {
                    UserDefaults.standard.set(highScoreHybrid, forKey: highScoreKeyHybrid)
                }
            }
        } else {
            if score > highScoreClassic {
                highScoreClassic = score
                if persistHighScores {
                    UserDefaults.standard.set(highScoreClassic, forKey: highScoreKeyClassic)
                }
            }
        }
    }
}
