#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="/Users/andrevandal/Documents/AI-Jobs/NMS-Sentinels"
APP_NAME="NMS Sentinels"
APP_BUNDLE="${PROJECT_DIR}/${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS}/MacOS"
RES_DIR="${CONTENTS}/Resources"
SPRITES_DST="${RES_DIR}/Sprites"
CACHE_DIR="/tmp/nms-sentinels-swift-cache"

mkdir -p "${CACHE_DIR}" "${MACOS_DIR}" "${SPRITES_DST}"

echo "1/4 Running unit tests on GameState & BiomeGenerator..."
swiftc -O -parse-as-library -module-cache-path "${CACHE_DIR}" \
  "${PROJECT_DIR}/Sources/Engine/GameState.swift" \
  "${PROJECT_DIR}/Sources/Engine/BiomeGenerator.swift" \
  "${PROJECT_DIR}/Tests/GameEngineTests.swift" \
  -o /tmp/nms_engine_tests
/tmp/nms_engine_tests

echo "2/4 Compiling standalone macOS executable (${APP_NAME})..."
swiftc -O -parse-as-library -module-cache-path "${CACHE_DIR}" \
  -framework AppKit \
  -framework SwiftUI \
  -framework SpriteKit \
  -framework AVFoundation \
  -framework CoreGraphics \
  "${PROJECT_DIR}/Sources/Engine/GameState.swift" \
  "${PROJECT_DIR}/Sources/Engine/BiomeGenerator.swift" \
  "${PROJECT_DIR}/Sources/Engine/SoundEngine.swift" \
  "${PROJECT_DIR}/Sources/Scene/PlanetScene.swift" \
  "${PROJECT_DIR}/Sources/Scene/RadarView.swift" \
  "${PROJECT_DIR}/Sources/App/HUDViews.swift" \
  "${PROJECT_DIR}/Sources/App/NMSSentinelsApp.swift" \
  -o "${MACOS_DIR}/NMSSentinels"

echo "3/4 Bundling sprites & generating macOS AppIcon..."
cp "${PROJECT_DIR}/Assets/Sprites/"*.png "${SPRITES_DST}/"

# Generate crisp 1024x1024 Atlas Dusk Sentinel AppIcon and pack directly into native Apple .icns format
SRC_ICON="${PROJECT_DIR}/Assets/Sprites/sentinel_SE.png"
cat > /tmp/make_icon.swift << 'EOF'
import Foundation
import AppKit
import CoreGraphics

let srcPath = CommandLine.arguments[1]
let outIcnsPath = CommandLine.arguments[2]

func renderIcon(size sz: Int) -> Data {
  let cs = CGColorSpaceCreateDeviceRGB()
  var buf = [UInt8](repeating: 0, count: sz * sz * 4)
  let ctx = CGContext(data: &buf, width: sz, height: sz, bitsPerComponent: 8, bytesPerRow: sz * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  let f = CGFloat(sz) / 1024.0
  let bgRect = CGRect(x: 44 * f, y: 44 * f, width: (1024 - 88) * f, height: (1024 - 88) * f)
  let bgPath = CGPath(roundedRect: bgRect, cornerWidth: 210 * f, cornerHeight: 210 * f, transform: nil)
  ctx.saveGState()
  ctx.addPath(bgPath)
  ctx.clip()

  let bgCols = [
    CGColor(red: 0.05, green: 0.07, blue: 0.14, alpha: 1),
    CGColor(red: 0.11, green: 0.14, blue: 0.25, alpha: 1),
    CGColor(red: 0.18, green: 0.08, blue: 0.16, alpha: 1)
  ] as CFArray
  if let g = CGGradient(colorsSpace: cs, colors: bgCols, locations: [0, 0.55, 1]) {
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: CGFloat(sz)), end: CGPoint(x: CGFloat(sz), y: 0), options: [])
  }

  ctx.setStrokeColor(CGColor(red: 0.35, green: 0.82, blue: 1.0, alpha: 0.20))
  ctx.setLineWidth(max(1.0, 3.0 * f))
  for i in stride(from: 128, to: 1024, by: 128) {
    let p = CGFloat(i) * f
    ctx.move(to: CGPoint(x: p, y: 0)); ctx.addLine(to: CGPoint(x: p, y: CGFloat(sz)))
    ctx.move(to: CGPoint(x: 0, y: p)); ctx.addLine(to: CGPoint(x: CGFloat(sz), y: p))
  }
  ctx.strokePath()

  let glowCols = [
    CGColor(red: 0.94, green: 0.22, blue: 0.24, alpha: 0.45),
    CGColor(red: 0.94, green: 0.22, blue: 0.24, alpha: 0.0)
  ] as CFArray
  if let gg = CGGradient(colorsSpace: cs, colors: glowCols, locations: [0, 1]) {
    ctx.drawRadialGradient(gg, startCenter: CGPoint(x: 512 * f, y: 512 * f), startRadius: 40 * f, endCenter: CGPoint(x: 512 * f, y: 512 * f), endRadius: 420 * f, options: [])
  }

  if let nsImg = NSImage(contentsOfFile: srcPath),
     let cg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
    let target: CGFloat = 680 * f
    let aspect = CGFloat(cg.width) / CGFloat(cg.height)
    let dw = aspect >= 1 ? target : target * aspect
    let dh = aspect >= 1 ? target / aspect : target
    ctx.draw(cg, in: CGRect(x: (CGFloat(sz) - dw) / 2, y: (CGFloat(sz) - dh) / 2, width: dw, height: dh))
  }
  ctx.restoreGState()

  ctx.setStrokeColor(CGColor(red: 0.35, green: 0.82, blue: 1.0, alpha: 0.65))
  ctx.setLineWidth(max(1.5, 14.0 * f))
  ctx.addPath(bgPath)
  ctx.strokePath()

  let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
  return rep.representation(using: .png, properties: [:]) ?? Data()
}

let chunks: [(String, Int)] = [
  ("icp4", 16), ("icp5", 32), ("icp6", 64),
  ("ic07", 128), ("ic08", 256), ("ic09", 512), ("ic10", 1024),
  ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512)
]

var body = Data()
for (tag, sz) in chunks {
  let png = renderIcon(size: sz)
  body.append(tag.data(using: .ascii)!)
  var len = UInt32(png.count + 8).bigEndian
  body.append(Data(bytes: &len, count: 4))
  body.append(png)
}

var icns = Data("icns".data(using: .ascii)!)
var totalLen = UInt32(body.count + 8).bigEndian
icns.append(Data(bytes: &totalLen, count: 4))
icns.append(body)
try icns.write(to: URL(fileURLWithPath: outIcnsPath))
EOF
swiftc -O -module-cache-path "${CACHE_DIR}" /tmp/make_icon.swift -o /tmp/make_icon
/tmp/make_icon "${SRC_ICON}" "${RES_DIR}/AppIcon.icns"

echo "4/4 Writing Info.plist & ad-hoc signing..."
cat > "${CONTENTS}/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>
  <string>NMS Sentinels</string>
  <key>CFBundleDisplayName</key>
  <string>NMS Sentinels</string>
  <key>CFBundleIdentifier</key>
  <string>com.andrevandal.NMSSentinels</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleExecutable</key>
  <string>NMSSentinels</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
EOF

rm -rf /tmp/NMSSentinelsStage && mkdir -p /tmp/NMSSentinelsStage
ditto --norsrc "${APP_BUNDLE}" "/tmp/NMSSentinelsStage/${APP_NAME}.app"
xattr -cr "/tmp/NMSSentinelsStage/${APP_NAME}.app"
codesign --force --deep --sign - "/tmp/NMSSentinelsStage/${APP_NAME}.app"
rm -rf "${APP_BUNDLE}"
ditto --norsrc "/tmp/NMSSentinelsStage/${APP_NAME}.app" "${APP_BUNDLE}"
echo "Build complete: ${APP_BUNDLE}"
