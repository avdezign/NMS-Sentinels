import Foundation

@main
enum GameEngineTests {
    static func main() {
var passed = 0
var failed = 0

func expect(_ cond: Bool, _ msg: String) {
    if cond {
        passed += 1
    } else {
        failed += 1
        fputs("FAIL: \(msg)\n", stderr)
    }
}

// 1. Level 1 setup: 50x50 board, 12 sentinels outside safe radius 4, center player
do {
    let gs = GameState(mode: .hybrid, persistHighScores: false)
    expect(gs.playerPos == GridPos(25, 25), "Player spawns at center (25,25)")
    expect(gs.sentinels.count == 12, "Level 1 spawns 12 Sentinels (got \(gs.sentinels.count))")
    expect(gs.sentinels.allSatisfy { $0.pos.chebyshevDistance(to: gs.playerPos) >= 5 }, "All Sentinels spawn at safe distance >= 5")
    expect(gs.empCharges == 1, "Starts with 1 EMP charge")
    expect(!gs.pickups.isEmpty, "Hybrid mode spawns board pickups")
}

// 2. Classic mode starts with 3 Jetpack jumps, 1 EMP, and spawns Deuterium plants (no shields/lives/EMP pickups)
do {
    let gs = GameState(mode: .classic, persistHighScores: false)
    expect(gs.jetpackCharges == 3, "Classic mode starts with 3 Jetpack charges")
    expect(gs.pickups.allSatisfy { $0.kind == .deuteriumPlant } && !gs.pickups.isEmpty, "Classic mode spawns glowing blue Deuterium plants only")
    expect(gs.empCharges == 1, "Classic mode starts with 1 EMP")
    expect(gs.shieldCharges == 0 && gs.extraLives == 0, "Classic mode has no shields or extra lives")
}

// 3. Simultaneous 8-way Sentinel pursuit & 2-Sentinel collision forming Debris Canister (Hybrid = 3 pts)
do {
    let gs = GameState(mode: .hybrid, persistHighScores: false)
    gs.configureCustomBoard(
        mode: .hybrid,
        player: GridPos(10, 10),
        sentinels: [GridPos(12, 10), GridPos(12, 12)]
    )
    // Player steps West -> (9, 10).
    // Both Sentinels step toward (9, 10):
    //   (12, 10) -> (11, 10)
    //   (12, 12) -> (11, 11) (no crash yet)
    let t1 = gs.performStep(dx: -1, dy: 0)
    expect(t1.didAct && gs.playerPos == GridPos(9, 10), "Player moved West to (9,10)")
    expect(gs.playerFacing == .w, "Player faces West after moving West")
    expect(gs.sentinels.count == 2, "Sentinels still alive before collision")

    // Next turn: set up guaranteed collision at (10,10)
    gs.configureCustomBoard(
        mode: .hybrid,
        player: GridPos(10, 10),
        sentinels: [GridPos(12, 9), GridPos(12, 11)]
    )
    // Player waits 1 turn at (10, 10):
    //   (12, 9) -> (11, 10)
    //   (12, 11) -> (11, 10) => COLLISION!
    let t2 = gs.performStep(dx: 0, dy: 0)
    expect(t2.newDebrisPositions == [GridPos(11, 10)], "2 colliding Sentinels create Debris Canister at (11,10)")
    expect(gs.sentinels.isEmpty, "Both Sentinels destroyed on collision")
    expect(gs.debris.count == 1 && gs.debris[0].pos == GridPos(11, 10), "Debris Canister persists at (11,10)")
    expect(t2.levelCleared, "Level clears when last Sentinels crash")
    expect(gs.score == 3 + 10, "Hybrid awards 3 pts for 2-crash + 10 level bonus (got \(gs.score))")
}

// 4. 3-Sentinel crash = 5 pts in Hybrid, and existing Debris Canister kills incoming Sentinel
do {
    let gs = GameState(mode: .hybrid, persistHighScores: false)
    gs.configureCustomBoard(
        mode: .hybrid,
        player: GridPos(10, 10),
        sentinels: [GridPos(13, 9), GridPos(13, 10), GridPos(13, 11), GridPos(10, 14)],
        debris: [GridPos(10, 13)]
    )
    // Player waits at (10,10):
    //   (13,9),(13,10),(13,11) all step to (12,10) -> 3-Sentinel crash (5 pts)
    //   (10,14) steps to (10,13) which has debris -> pile kill (1 pt)
    let t = gs.performStep(dx: 0, dy: 0)
    expect(t.newDebrisPositions == [GridPos(12, 10)], "3-way crash creates Debris Canister at (12,10)")
    expect(t.pileKillPositions == [GridPos(10, 13)], "Sentinel walking into Debris Canister dies")
    expect(gs.sentinels.isEmpty && t.levelCleared, "All Sentinels eliminated")
    expect(gs.score == 5 + 1 + 10, "Score = 5 (3-crash) + 1 (pile) + 10 (level) = 16 (got \(gs.score))")
}

// 5. Blocked walk into solid Debris Canister & board edges
do {
    let gs = GameState(mode: .hybrid, persistHighScores: false)
    gs.configureCustomBoard(mode: .hybrid, player: GridPos(0, 0), sentinels: [GridPos(10, 10)], debris: [GridPos(1, 0)])
    let tEdge = gs.performStep(dx: -1, dy: 0)
    expect(!tEdge.didAct && gs.playerPos == GridPos(0, 0), "Cannot step off 50x50 board boundary")
    let tDebris = gs.performStep(dx: 1, dy: 0)
    expect(!tDebris.didAct && gs.playerPos == GridPos(0, 0), "Cannot walk straight into solid Debris Canister")
}

// 6. Random Jetpack Jump landing directly on Sentinel is FATAL even with Exosuit Shield!
do {
    let gs = GameState(mode: .hybrid, persistHighScores: false)
    gs.configureCustomBoard(
        mode: .hybrid,
        player: GridPos(10, 10),
        sentinels: [GridPos(30, 30)],
        shieldCharges: 2
    )
    let t = gs.performJetpackJump(forcedDestination: GridPos(30, 30))
    expect(t.wasJetpack && t.jetpackFatalDirectHit && t.playerDied && gs.isGameOver, "Jetpack landing directly on Sentinel kills player immediately")
}

// 7. EMP Blast clears all 8 adjacent tiles (leaves Debris in Hybrid, vaporizes cleanly in Classic)
do {
    let gsH = GameState(mode: .hybrid, persistHighScores: false)
    gsH.configureCustomBoard(
        mode: .hybrid,
        player: GridPos(20, 20),
        sentinels: [GridPos(21, 20), GridPos(19, 19), GridPos(30, 30)],
        empCharges: 1
    )
    let tH = gsH.performEMPBlast()
    expect(tH.empDestroyedPositions.count == 2, "EMP destroys 2 adjacent Sentinels")
    expect(gsH.empCharges == 0, "EMP charge consumed")
    expect(gsH.debris.count == 2, "Hybrid EMP leaves Debris Canisters")
    expect(gsH.sentinels.count == 1 && gsH.sentinels[0].pos == GridPos(29, 29), "Distant Sentinel still steps closer after EMP")

    let gsC = GameState(mode: .classic, persistHighScores: false)
    gsC.configureCustomBoard(
        mode: .classic,
        player: GridPos(20, 20),
        sentinels: [GridPos(21, 20), GridPos(30, 30)],
        empCharges: 1
    )
    let tC = gsC.performEMPBlast()
    expect(tC.empDestroyedPositions.count == 1 && gsC.debris.isEmpty, "Classic EMP disintegrates Sentinel cleanly without debris")
}

// 8. Exosuit Shield auto-deflects Sentinel contact & Sentinels eat pickups
do {
    let gs = GameState(mode: .hybrid, persistHighScores: false)
    gs.configureCustomBoard(
        mode: .hybrid,
        player: GridPos(10, 10),
        sentinels: [GridPos(11, 10), GridPos(15, 10)],
        pickups: [(GridPos(14, 10), .emp)],
        shieldCharges: 1
    )
    let t = gs.performStep(dx: 0, dy: 0)
    expect(!t.playerDied && !gs.isGameOver, "Exosuit Shield saves player from Sentinel stepping onto them")
    expect(gs.shieldCharges == 0, "Exosuit Shield charge consumed")
    expect(t.shieldBlockPositions == [GridPos(10, 10)], "Shield block recorded")
    expect(gs.pickups.isEmpty && t.destroyedPickups == [GridPos(14, 10)], "Sentinel destroys pickup when stepping onto it")
}

// 9. Extra Suit Core (Life) intercepts fatal hit
do {
    let gs = GameState(mode: .hybrid, persistHighScores: false)
    gs.configureCustomBoard(
        mode: .hybrid,
        player: GridPos(10, 10),
        sentinels: [GridPos(11, 10)],
        extraLives: 1
    )
    let t = gs.performStep(dx: 0, dy: 0)
    expect(t.playerDied && t.usedExtraLife && !gs.isGameOver, "Extra Suit Core saves from Game Over")
    expect(gs.extraLives == 0, "Extra life consumed")
}

// 10. Level-based planet biomes vary across levels & generate valid 512x512 CGImages
do {
    let names = (1...6).map { BiomeCatalog.biome(forLevel: $0).planetName }
    expect(Set(names).count == 6, "Levels 1..6 cycle through 6 distinct planets")
    let img = BiomeTextureCache.shared.terrainImage(for: BiomeCatalog.biome(forLevel: 1))
    expect(img.width == 512 && img.height == 512, "Procedural biome surface texture is 512x512")
}

// 11. Jetpack distance is strictly 2..15 tiles, consumes 1 of 3 charges, rejects at 0, and Deuterium plant restores +1
do {
    let gs = GameState(mode: .hybrid, persistHighScores: false)
    expect(gs.jetpackCharges == 3, "Hybrid mode starts with 3 Jetpack charges")

    // Verify 150 random jumps stay strictly within [2, 15] Chebyshev distance (even from corners!)
    var allInRange = true
    for i in 0..<150 {
        let start = (i % 3 == 0) ? GridPos(0, 0) : (i % 3 == 1 ? GridPos(49, 49) : GridPos(25, 25))
        gs.configureCustomBoard(mode: .hybrid, player: start, sentinels: [GridPos(25, 0)], jetpackCharges: 3)
        let t = gs.performJetpackJump()
        let d = t.playerFrom.chebyshevDistance(to: t.playerTo)
        if !t.didAct || d < 2 || d > 15 {
            allInRange = false
            break
        }
    }
    expect(allInRange, "All 150 random Jetpack jumps land strictly 2..15 squares away")

    // Verify 0-charge rejection and Deuterium plant +1 Jetpack recharge
    gs.configureCustomBoard(
        mode: .hybrid,
        player: GridPos(20, 20),
        sentinels: [GridPos(45, 45)],
        pickups: [(GridPos(21, 20), .deuteriumPlant)],
        jetpackCharges: 0
    )
    let tEmpty = gs.performJetpackJump()
    expect(!tEmpty.didAct && gs.jetpackCharges == 0, "Cannot Jetpack jump with 0 charges")

    let tHarvest = gs.performStep(dx: 1, dy: 0)
    expect(tHarvest.pickedUp == .deuteriumPlant && gs.jetpackCharges == 1, "Collecting Deuterium plant grants +1 Jetpack charge")

    let tUse = gs.performJetpackJump(forcedDestination: GridPos(25, 25))
    expect(tUse.didAct && tUse.wasJetpack && gs.jetpackCharges == 0, "Using Jetpack consumes 1 charge")

    // Verify hard Jetpack cap of 3 on Levels 1..4 and 2 on Level 5+
    gs.configureCustomBoard(
        mode: .hybrid,
        level: 4,
        player: GridPos(20, 20),
        sentinels: [GridPos(45, 45)],
        pickups: [(GridPos(21, 20), .deuteriumPlant)],
        jetpackCharges: 3
    )
    expect(gs.maxJetpackCharges == 3, "Level 4 max Jetpack cap is 3")
    _ = gs.performStep(dx: 1, dy: 0)
    expect(gs.jetpackCharges == 3, "Harvesting Deuterium at 3/3 on Level 4 never exceeds cap of 3")

    // Level 5 reduces max Jetpack cap to 2
    gs.setupLevel(level: 5, carryOverResources: true)
    expect(gs.maxJetpackCharges == 2 && gs.jetpackCharges == 2, "Level 5 caps Jetpack charges at 2")

    gs.configureCustomBoard(
        mode: .hybrid,
        level: 5,
        player: GridPos(20, 20),
        sentinels: [GridPos(45, 45)],
        pickups: [(GridPos(21, 20), .deuteriumPlant), (GridPos(22, 20), .deuteriumPlant)],
        jetpackCharges: 1
    )
    _ = gs.performStep(dx: 1, dy: 0)
    expect(gs.jetpackCharges == 2, "Deuterium on Level 5 recharges from 1 to 2")
    _ = gs.performStep(dx: 1, dy: 0)
    expect(gs.jetpackCharges == 2, "Harvesting second Deuterium at 2/2 on Level 5 never exceeds cap of 2")
}

print("NMS Sentinels Engine Tests: \(passed) passed, \(failed) failed")
if failed > 0 { exit(1) }
    }
}
