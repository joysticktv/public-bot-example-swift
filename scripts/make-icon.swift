import AppKit

// Renders a stylized joystick app icon at 1024×1024 and emits AppIcon.icns.
// Drawn entirely with CoreGraphics so it renders reliably headless (no SF
// Symbol / running-app dependency). Usage: swift scripts/make-icon.swift <out.icns>

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns"
let px = 1024
let cs = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8,
                          bytesPerRow: 0, space: cs,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fatalError("no context")
}
let S = CGFloat(px)

// Rounded-rect clip (macOS "squircle"-ish) + diagonal gradient background.
let bg = CGPath(roundedRect: CGRect(x: 0, y: 0, width: S, height: S),
                cornerWidth: S * 0.22, cornerHeight: S * 0.22, transform: nil)
ctx.addPath(bg); ctx.clip()
let grad = CGGradient(colorsSpace: cs,
                      colors: [CGColor(red: 0.42, green: 0.30, blue: 0.96, alpha: 1),
                               CGColor(red: 0.19, green: 0.55, blue: 0.99, alpha: 1)] as CFArray,
                      locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: S), end: CGPoint(x: S, y: 0), options: [])

// Soft drop shadow for the joystick.
ctx.setShadow(offset: CGSize(width: 0, height: -S * 0.012), blur: S * 0.03,
              color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.25))
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))

// Base ellipse.
let baseW = S * 0.46, baseH = S * 0.13
ctx.fillEllipse(in: CGRect(x: (S - baseW) / 2, y: S * 0.24, width: baseW, height: baseH))

// Stick (rounded rect) from base up to the ball.
let stickW = S * 0.11
let stick = CGPath(roundedRect: CGRect(x: (S - stickW) / 2, y: S * 0.28, width: stickW, height: S * 0.34),
                   cornerWidth: stickW / 2, cornerHeight: stickW / 2, transform: nil)
ctx.addPath(stick); ctx.fillPath()

// Ball on top.
let ballR = S * 0.15
ctx.fillEllipse(in: CGRect(x: S / 2 - ballR, y: S * 0.58, width: ballR * 2, height: ballR * 2))

guard let cg = ctx.makeImage() else { fatalError("no image") }

// Build an .iconset at the required sizes, then iconutil → .icns.
let fm = FileManager.default
let iconset = NSTemporaryDirectory() + "JoyBar.iconset"
try? fm.removeItem(atPath: iconset)
try! fm.createDirectory(atPath: iconset, withIntermediateDirectories: true)

func write(_ side: Int, _ name: String) {
    guard let scaled = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                 bytesPerRow: 0, space: cs,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    scaled.interpolationQuality = .high
    scaled.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
    guard let img = scaled.makeImage() else { return }
    let rep = NSBitmapImageRep(cgImage: img)
    guard let data = rep.representation(using: .png, properties: [:]) else { return }
    try? data.write(to: URL(fileURLWithPath: "\(iconset)/\(name).png"))
}
for (side, base) in [(16, "icon_16x16"), (32, "icon_32x32"), (64, "icon_64x64"),
                     (128, "icon_128x128"), (256, "icon_256x256"), (512, "icon_512x512"), (1024, "icon_512x512@2x")] {
    write(side, base)
}
// @2x aliases
for (side, name) in [(32, "icon_16x16@2x"), (64, "icon_32x32@2x"), (256, "icon_128x128@2x"), (512, "icon_256x256@2x")] {
    write(side, name)
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconset, "-o", out]
try! proc.run(); proc.waitUntilExit()
print(proc.terminationStatus == 0 ? "wrote \(out)" : "iconutil failed")
