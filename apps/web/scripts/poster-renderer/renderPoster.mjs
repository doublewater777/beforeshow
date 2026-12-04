import { execFile } from "node:child_process";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import { encodeQrMatrix } from "./qrcodeSvg.mjs";
import { encodeApprovedShowShareUrl } from "./shareLink.mjs";
import {
  buildApprovedShowPosterPages,
  deriveCoverHero,
  formatDateRange,
  formatDisplaySongTitle,
  formatVenueDisplay,
  selectFeaturedSongs,
} from "./template.mjs";

const execFileAsync = promisify(execFile);

const MACOS_COREGRAPHICS_RENDERER_SWIFT = `
import AppKit
import Foundation

struct ArtistItem: Decodable {
    let name: String
    let tier: String?
    let isNewlyAdded: Bool?
}

struct SongItem: Decodable {
    let order: Int?
    let displayTitle: String
    let artistName: String?
    let isNewlyAdded: Bool?
}

struct PosterSpec: Decodable {
    let kind: String
    let mode: String
    let outPath: String
    let mastheadLeft: String
    let mastheadRight: String
    let kicker: String
    let heroLine1: String
    let heroLine2: String
    let fullShowLine: String
    let city: String
    let dateText: String
    let approvalDate: String
    let venueLine: String
    let venueAddress: String?
    let approvalMeta: String
    let isAmendment: Bool
    let isFestival: Bool
    let showArtistOnRow: Bool
    let artists: [ArtistItem]
    let songs: [SongItem]
    let sampleFestivalSongs: String?
    let totalSongs: Int
    let totalDocPages: Int
    let pageNumber: Int?
    let totalSetlistPages: Int?
    let qrSize: Int
    let qrBits: String
    let outputFormat: String?
    let outputScale: CGFloat?
    let artistAvatarPath: String?
}

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> NSColor {
    NSColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
}

func sysFont(_ size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
    NSFont.systemFont(ofSize: size, weight: weight)
}

func monoDigitFont(_ size: CGFloat, weight: NSFont.Weight = .bold) -> NSFont {
    NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
}

func serifBoldFont(_ size: CGFloat) -> NSFont {
    NSFont(name: "STSongti-SC-Black", size: size)
        ?? NSFont(name: "Songti SC", size: size)
        ?? NSFont.systemFont(ofSize: size, weight: .heavy)
}

func measureWidth(_ text: String, font: NSFont, kern: CGFloat = 0) -> CGFloat {
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .kern: kern]
    return ceil((text as NSString).size(withAttributes: attrs).width)
}

func drawText(
    _ text: String,
    rect: CGRect,
    font: NSFont,
    color: NSColor,
    align: NSTextAlignment = .left,
    lineBreak: NSLineBreakMode = .byTruncatingTail,
    kern: CGFloat = 0,
    lineSpacing: CGFloat = 4
) {
    let style = NSMutableParagraphStyle()
    style.alignment = align
    style.lineBreakMode = lineBreak
    style.lineSpacing = lineSpacing
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
        .paragraphStyle: style,
        .kern: kern,
    ]
    (text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attrs)
}

func fillRounded(_ rect: CGRect, radius: CGFloat, fill: NSColor, stroke: NSColor? = nil, lineWidth: CGFloat = 2) {
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    fill.setFill()
    path.fill()
    if let s = stroke {
        s.setStroke()
        path.lineWidth = lineWidth
        path.stroke()
    }
}

func fillRoundedWithLeftBar(_ cg: CGContext, rect: CGRect, radius: CGFloat, fill: NSColor, barColor: NSColor, barWidth: CGFloat, stroke: NSColor, lineWidth: CGFloat) {
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    fill.setFill()
    path.fill()
    cg.saveGState()
    path.addClip()
    barColor.setFill()
    cg.fill(CGRect(x: rect.minX, y: rect.minY, width: barWidth, height: rect.height))
    cg.restoreGState()
    stroke.setStroke()
    path.lineWidth = lineWidth
    path.stroke()
}

func drawDashedLine(_ cg: CGContext, from p1: CGPoint, to p2: CGPoint, color: NSColor, width: CGFloat = 1.5, dash: [CGFloat] = [8, 6]) {
    cg.saveGState()
    cg.setStrokeColor(color.cgColor)
    cg.setLineWidth(width)
    cg.setLineDash(phase: 0, lengths: dash)
    cg.move(to: p1)
    cg.addLine(to: p2)
    cg.strokePath()
    cg.restoreGState()
}

func drawOfficialSeal(_ cg: CGContext, center: CGPoint, city: String) {
    let sealRed = color(208, 38, 54, 0.86)
    cg.saveGState()
    cg.translateBy(x: center.x, y: center.y)
    cg.rotate(by: -12.0 * .pi / 180.0)

    let outerR: CGFloat = 84
    let innerR: CGFloat = 73

    color(255, 253, 249, 0.82).setFill()
    NSBezierPath(ovalIn: CGRect(x: -outerR, y: -outerR, width: outerR * 2, height: outerR * 2)).fill()

    let outerPath = NSBezierPath(ovalIn: CGRect(x: -outerR, y: -outerR, width: outerR * 2, height: outerR * 2))
    sealRed.setStroke()
    outerPath.lineWidth = 4.0
    outerPath.stroke()

    cg.saveGState()
    cg.setStrokeColor(sealRed.withAlphaComponent(0.75).cgColor)
    cg.setLineWidth(1.8)
    cg.setLineDash(phase: 0, lengths: [6, 4])
    cg.strokeEllipse(in: CGRect(x: -innerR, y: -innerR, width: innerR * 2, height: innerR * 2))
    cg.restoreGState()

    drawText("★", rect: CGRect(x: -40, y: -64, width: 80, height: 32), font: sysFont(26, weight: .black), color: sealRed, align: .center)
    drawText("文旅审批公示", rect: CGRect(x: -68, y: -32, width: 136, height: 24), font: sysFont(16, weight: .heavy), color: sealRed, align: .center, kern: 1.2)
    drawText("准予许可", rect: CGRect(x: -70, y: -6, width: 140, height: 38), font: serifBoldFont(29), color: sealRed, align: .center, kern: 1.5)
    let sub = (city.isEmpty ? "官方" : city) + "核验"
    drawText(sub, rect: CGRect(x: -64, y: 34, width: 128, height: 24), font: sysFont(16, weight: .bold), color: sealRed, align: .center, kern: 1.0)

    cg.restoreGState()
}

func drawAspectFillImage(_ image: NSImage, in rect: CGRect, cg: CGContext, topBias: CGFloat = 0.22) {
    let imgSize = image.size
    guard imgSize.width > 0, imgSize.height > 0 else { return }
    let scaleX = rect.width / imgSize.width
    let scaleY = rect.height / imgSize.height
    let fillScale = max(scaleX, scaleY)
    let drawW = imgSize.width * fillScale
    let drawH = imgSize.height * fillScale
    let drawX = rect.minX + (rect.width - drawW) * 0.5
    let drawY = rect.minY + (rect.height - drawH) * topBias
    cg.saveGState()
    cg.clip(to: rect)
    image.draw(in: CGRect(x: drawX, y: drawY, width: drawW, height: drawH), from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
    cg.restoreGState()
}

func drawCircularAvatar(_ path: String?, center: CGPoint, radius: CGFloat, cg: CGContext, ringColor: NSColor, strokeColor: NSColor) -> Bool {
    guard let path, !path.isEmpty, let image = NSImage(contentsOfFile: path) else { return false }
    let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: 8), blur: 18, color: NSColor(calibratedWhite: 0, alpha: 0.24).cgColor)
    ringColor.setFill()
    NSBezierPath(ovalIn: rect.insetBy(dx: -5, dy: -5)).fill()
    cg.restoreGState()

    cg.saveGState()
    NSBezierPath(ovalIn: rect).addClip()
    drawAspectFillImage(image, in: rect, cg: cg, topBias: 0.18)
    cg.restoreGState()

    strokeColor.setStroke()
    let border = NSBezierPath(ovalIn: rect.insetBy(dx: -5, dy: -5))
    border.lineWidth = 2.5
    border.stroke()
    return true
}

func renderDarkStageCover(_ spec: PosterSpec, cg: CGContext, baseWidth: CGFloat, baseHeight: CGFloat) {
    let fullRect = CGRect(x: 0, y: 0, width: baseWidth, height: baseHeight)
    let space = CGColorSpaceCreateDeviceRGB()

    // Deterministic rich concert palette when artist portrait is absent
    let palettes: [(NSColor, NSColor, NSColor)] = [
        (color(26, 44, 92), color(12, 16, 32), color(126, 178, 255)),
        (color(92, 24, 42), color(16, 10, 18), color(255, 134, 150)),
        (color(88, 52, 22), color(16, 12, 10), color(255, 198, 122)),
        (color(56, 28, 86), color(14, 10, 24), color(206, 152, 255)),
        (color(20, 68, 74), color(10, 18, 22), color(120, 228, 224))
    ]
    let hashVal = (spec.city + spec.heroLine1).unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
    let pal = palettes[hashVal % palettes.count]

    color(8, 8, 13).setFill()
    cg.fill(fullRect)

    let hasAvatar: Bool
    if let avatarPath = spec.artistAvatarPath, !avatarPath.isEmpty, let img = NSImage(contentsOfFile: avatarPath) {
        hasAvatar = true
        // Full-bleed artist portrait in upper/main canvas
        drawAspectFillImage(img, in: CGRect(x: 0, y: 0, width: baseWidth, height: baseHeight * 0.88), cg: cg, topBias: 0.14)

        // Subtle top vignette for crisp pill contrast
        let topGradColors = [color(6, 6, 10, 0.56).cgColor, color(6, 6, 10, 0.0).cgColor] as CFArray
        if let g = CGGradient(colorsSpace: space, colors: topGradColors, locations: [0, 1]) {
            cg.drawLinearGradient(g, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 260), options: [])
        }
        // Deep cinema bottom fade for editorial typography & dark stage harmony
        let botGradColors = [
            color(7, 7, 12, 0.0).cgColor,
            color(7, 7, 12, 0.42).cgColor,
            color(7, 7, 12, 0.88).cgColor,
            color(7, 7, 12, 0.98).cgColor,
            color(7, 7, 12, 1.0).cgColor
        ] as CFArray
        if let g = CGGradient(colorsSpace: space, colors: botGradColors, locations: [0.0, 0.36, 0.64, 0.82, 1.0]) {
            cg.drawLinearGradient(g, start: CGPoint(x: 0, y: 420), end: CGPoint(x: 0, y: baseHeight), options: [.drawsAfterEndLocation])
        }
    } else {
        hasAvatar = false
        let bgColors = [pal.0.cgColor, pal.1.cgColor, color(7, 7, 12).cgColor] as CFArray
        if let g = CGGradient(colorsSpace: space, colors: bgColors, locations: [0.0, 0.58, 1.0]) {
            cg.drawLinearGradient(g, start: CGPoint(x: baseWidth * 0.5, y: 0), end: CGPoint(x: baseWidth * 0.5, y: baseHeight), options: [])
        }
        // Stage spotlight radial bloom
        let glowColors = [pal.2.withAlphaComponent(0.32).cgColor, pal.2.withAlphaComponent(0.0).cgColor] as CFArray
        if let rg = CGGradient(colorsSpace: space, colors: glowColors, locations: [0, 1]) {
            cg.drawRadialGradient(rg, startCenter: CGPoint(x: baseWidth * 0.5, y: 310), startRadius: 0, endCenter: CGPoint(x: baseWidth * 0.5, y: 360), endRadius: 560, options: [.drawsBeforeStartLocation])
        }
        // Vinyl / stage ring geometric accent
        cg.saveGState()
        for r in [180.0, 260.0, 340.0] {
            let circle = NSBezierPath(ovalIn: CGRect(x: baseWidth * 0.5 - r, y: 420 - r, width: r * 2, height: r * 2))
            NSColor.white.withAlphaComponent(0.06).setStroke()
            circle.lineWidth = 2.0
            circle.stroke()
        }
        cg.restoreGState()
    }

    let accentRed = color(232, 53, 70)
    let warmGold = color(255, 224, 118)
    let textPrimary = color(248, 245, 238)
    let textSoft = color(200, 196, 206)

    // Top-left frosted official badge
    let badgeText = spec.totalSongs > 0
        ? "官方过审 · 报批 \\(spec.totalSongs) 首"
        : "文旅过审 · \\(spec.city)"
    let badgeFont = sysFont(24, weight: .bold)
    let badgeW = min(560, measureWidth(badgeText, font: badgeFont, kern: 0.4) + 64)
    let badgeRect = CGRect(x: 64, y: 64, width: badgeW, height: 54)
    fillRounded(badgeRect, radius: 27, fill: color(10, 10, 16, 0.62), stroke: NSColor.white.withAlphaComponent(0.18), lineWidth: 1.5)
    (spec.totalSongs > 0 ? warmGold : accentRed).setFill()
    cg.fillEllipse(in: CGRect(x: 88, y: 84, width: 14, height: 14))
    drawText(badgeText, rect: CGRect(x: 112, y: 76, width: badgeW - 60, height: 32), font: badgeFont, color: textPrimary, kern: 0.4)

    // Bottom editorial typography block
    let accentBar = CGRect(x: 68, y: 942, width: 64, height: 6)
    fillRounded(accentBar, radius: 3, fill: spec.totalSongs > 0 ? warmGold : (hasAvatar ? accentRed : pal.2))

    // Bold Artist / Main Title
    var titleSize: CGFloat = spec.heroLine1.count > 8 ? 72 : 88
    var titleFont = sysFont(titleSize, weight: .black)
    while measureWidth(spec.heroLine1, font: titleFont, kern: -1.2) > 944 && titleSize > 52 {
        titleSize -= 4
        titleFont = sysFont(titleSize, weight: .black)
    }
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: 6), blur: 18, color: NSColor(calibratedWhite: 0, alpha: 0.55).cgColor)
    drawText(spec.heroLine1, rect: CGRect(x: 64, y: 966, width: 952, height: 118), font: titleFont, color: textPrimary, kern: -1.2)
    cg.restoreGState()

    // Full tour line subtitle
    drawText(spec.fullShowLine, rect: CGRect(x: 68, y: 1094, width: 944, height: 76), font: sysFont(30, weight: .semibold), color: textSoft, lineBreak: .byWordWrapping, lineSpacing: 6)

    // Hairline divider
    NSColor.white.withAlphaComponent(0.14).setFill()
    cg.fill(CGRect(x: 68, y: 1200, width: 944, height: 1.5))

    // Date & Venue footer
    drawText(spec.dateText, rect: CGRect(x: 68, y: 1226, width: 944, height: 42), font: monoDigitFont(34, weight: .heavy), color: warmGold)
    drawText(spec.venueLine, rect: CGRect(x: 68, y: 1280, width: 944, height: 38), font: sysFont(28, weight: .semibold), color: textPrimary.withAlphaComponent(0.88))
    if spec.totalSongs > 0 {
        let previewLine = spec.songs.prefix(4).map { "《\\($0.displayTitle)》" }.joined(separator: "  ")
        drawText(previewLine, rect: CGRect(x: 68, y: 1334, width: 944, height: 34), font: sysFont(23, weight: .medium), color: textSoft.withAlphaComponent(0.82))
    } else {
        let cleanSrc = spec.approvalMeta
            .replacingOccurrences(of: "来源：", with: "")
            .replacingOccurrences(of: " · 以现场为准", with: "")
        drawText(cleanSrc, rect: CGRect(x: 68, y: 1334, width: 944, height: 34), font: sysFont(22, weight: .medium), color: textSoft.withAlphaComponent(0.68))
    }
}

func renderSpec(_ spec: PosterSpec) throws {
    let baseWidth: CGFloat = 1080
    let baseHeight: CGFloat = 1440
    let scale = spec.outputScale ?? 1.0
    let width = Int((baseWidth * scale).rounded())
    let height = Int((baseHeight * scale).rounded())
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: width,
        pixelsHigh: height,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ), let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
        throw NSError(domain: "PosterRenderer", code: 1)
    }

    NSGraphicsContext.saveGraphicsState()
    let cg = ctx.cgContext
    cg.translateBy(x: 0, y: CGFloat(height))
    cg.scaleBy(x: scale, y: -scale)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)

    if spec.mode == "cover" {
        renderDarkStageCover(spec, cg: cg, baseWidth: baseWidth, baseHeight: baseHeight)
        NSGraphicsContext.restoreGraphicsState()
        let encodedData: Data?
        if spec.outputFormat == "jpeg" {
            encodedData = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.84])
        } else {
            encodedData = rep.representation(using: .png, properties: [:])
        }
        guard let outData = encodedData else {
            throw NSError(domain: "PosterRenderer", code: 2)
        }
        try outData.write(to: URL(fileURLWithPath: spec.outPath))
        return
    }

    let paperBg = color(234, 227, 213)      // #EAE3D5 warm archival paper
    let sheetBg = color(255, 253, 249)      // #FFFDF9 crisp zine sheet
    let tintBg = color(247, 242, 231)       // #F7F2E7 warm sand block
    let ink = color(25, 23, 21)             // #191715 newspaper ink
    let inkSoft = color(92, 85, 73)         // #5C5549 secondary ink
    let inkFaint = color(138, 129, 115)     // #8A8173 muted label ink
    let rule = color(223, 216, 200)         // #DFD8C8 notebook rule
    let crimson = color(217, 43, 58)        // #D92B3A Xiaohongshu / official seal red
    let crimsonSoft = color(255, 240, 242)  // #FFF0F2 blush row tint
    let highlighter = color(255, 225, 105)  // #FFE169 yellow highlighter marker
    let gold = color(122, 92, 36)           // #7A5C24 brass accent

    // 1. Outer paper background + subtle tactile dot grid
    paperBg.setFill()
    cg.fill(CGRect(x: 0, y: 0, width: baseWidth, height: baseHeight))
    color(25, 23, 21, 0.055).setFill()
    for gx in stride(from: 16, to: Int(baseWidth), by: 24) {
        for gy in stride(from: 16, to: Int(baseHeight), by: 24) {
            cg.fillEllipse(in: CGRect(x: CGFloat(gx), y: CGFloat(gy), width: 2.2, height: 2.2))
        }
    }

    // 2. Main Editorial Sheet with soft drop shadow
    let sheetRect = CGRect(x: 44, y: 38, width: 992, height: 1364)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: 14), blur: 32, color: color(28, 24, 18, 0.14).cgColor)
    let sheetPath = NSBezierPath(roundedRect: sheetRect, xRadius: 32, yRadius: 32)
    sheetBg.setFill()
    sheetPath.fill()
    cg.restoreGState()

    cg.saveGState()
    sheetPath.addClip()

    crimson.setFill()
    cg.fill(CGRect(x: sheetRect.minX, y: sheetRect.minY, width: sheetRect.width, height: 14))

    // 3. Top Masthead (y: 52 .. 124)
    crimson.setFill()
    cg.fill(CGRect(x: 88, y: 78, width: 15, height: 15))
    drawText(spec.mastheadLeft, rect: CGRect(x: 114, y: 71, width: 520, height: 30), font: sysFont(21, weight: .heavy), color: ink, kern: 1.0)

    let pillFont = sysFont(19, weight: .bold)
    let pillW = measureWidth(spec.mastheadRight, font: pillFont, kern: 0.4) + 40
    let pillRect = CGRect(x: 992 - pillW, y: 66, width: pillW, height: 38)
    fillRounded(pillRect, radius: 19, fill: ink)
    drawText(spec.mastheadRight, rect: CGRect(x: pillRect.minX, y: 73, width: pillW, height: 26), font: pillFont, color: sheetBg, align: .center, kern: 0.4)

    // Newspaper double rule
    ink.setFill()
    cg.fill(CGRect(x: 88, y: 118, width: 904, height: 2.5))
    cg.fill(CGRect(x: 88, y: 124, width: 904, height: 1.0))

    let ripY: CGFloat = 1196

    if spec.kind == "cover" {
        let kickerFont = sysFont(23, weight: .heavy)
        let kickerW = min(680, measureWidth(spec.kicker, font: kickerFont, kern: 0.4) + 40)
        let kickerRect = CGRect(x: 88, y: 148, width: kickerW, height: 46)
        fillRounded(kickerRect, radius: 11, fill: crimson)
        drawText(spec.kicker, rect: CGRect(x: 108, y: 157, width: kickerW - 36, height: 30), font: kickerFont, color: .white, kern: 0.4)

        let hasPosterAvatar = drawCircularAvatar(
            spec.artistAvatarPath,
            center: CGPoint(x: 754, y: 238),
            radius: 56,
            cg: cg,
            ringColor: sheetBg,
            strokeColor: ink
        )
        let h1MaxW: CGFloat = hasPosterAvatar ? 580 : 685
        var h1Size: CGFloat = spec.heroLine1.count > 8 ? 72 : 84
        var h1Font = sysFont(h1Size, weight: .black)
        while measureWidth(spec.heroLine1, font: h1Font, kern: -1.5) > h1MaxW && h1Size > 48 {
            h1Size -= 4
            h1Font = sysFont(h1Size, weight: .black)
        }
        drawText(spec.heroLine1, rect: CGRect(x: 88, y: 208, width: h1MaxW + 10, height: 104), font: h1Font, color: ink, kern: -1.5)

        drawOfficialSeal(cg, center: CGPoint(x: hasPosterAvatar ? 906 : 896, y: 238), city: spec.city)

        var h2Size: CGFloat = spec.heroLine2.count > 14 ? 50 : 58
        var h2Font = sysFont(h2Size, weight: .black)
        while measureWidth(spec.heroLine2, font: h2Font, kern: -1.0) > 884 && h2Size > 40 {
            h2Size -= 3
            h2Font = sysFont(h2Size, weight: .black)
        }
        let h2Width = min(900, measureWidth(spec.heroLine2, font: h2Font, kern: -1.0) + 22)
        fillRounded(CGRect(x: 84, y: 344, width: h2Width, height: 34), radius: 7, fill: highlighter)
        drawText(spec.heroLine2, rect: CGRect(x: 88, y: 316, width: 904, height: 76), font: h2Font, color: ink, kern: -1.0)

        drawText(spec.fullShowLine, rect: CGRect(x: 88, y: 402, width: 904, height: 34), font: sysFont(22, weight: .semibold), color: inkSoft)

        // Editorial Date & Venue Strip (y: 452 .. 596)
        let metaRect = CGRect(x: 88, y: 452, width: 904, height: 144)
        tintBg.setFill()
        cg.fill(metaRect)
        ink.setFill()
        cg.fill(CGRect(x: 88, y: 452, width: 904, height: 2.0))
        cg.fill(CGRect(x: 88, y: 594, width: 904, height: 2.0))
        cg.fill(CGRect(x: 506, y: 452, width: 2.0, height: 144))

        drawText("DATE · 演出排期", rect: CGRect(x: 110, y: 470, width: 376, height: 24), font: sysFont(18, weight: .heavy), color: inkFaint, kern: 0.8)
        let dateFontSize: CGFloat = spec.dateText.count > 18 ? 27 : 31
        drawText(spec.dateText, rect: CGRect(x: 110, y: 500, width: 382, height: 42), font: monoDigitFont(dateFontSize, weight: .heavy), color: ink)
        drawText("批文公示：" + spec.approvalDate, rect: CGRect(x: 110, y: 548, width: 382, height: 28), font: sysFont(19, weight: .medium), color: inkSoft)

        drawText("VENUE · 审批场馆", rect: CGRect(x: 530, y: 470, width: 440, height: 24), font: sysFont(18, weight: .heavy), color: inkFaint, kern: 0.8)
        let venueFontSize: CGFloat = spec.venueLine.count > 14 ? 26 : 29
        drawText(spec.venueLine, rect: CGRect(x: 530, y: 500, width: 446, height: 42), font: sysFont(venueFontSize, weight: .heavy), color: ink)
        if let addr = spec.venueAddress, !addr.isEmpty {
            drawText(addr, rect: CGRect(x: 530, y: 548, width: 446, height: 28), font: sysFont(19, weight: .medium), color: inkSoft)
        }

        // Highlight Section
        if spec.isFestival {
            fillRounded(CGRect(x: 88, y: 620, width: 138, height: 36), radius: 7, fill: highlighter, stroke: ink, lineWidth: 1.5)
            drawText("★ 阵容划重点", rect: CGRect(x: 88, y: 625, width: 138, height: 26), font: sysFont(18, weight: .heavy), color: ink, align: .center)
            drawText("过审参演乐队与艺人（共 \\(spec.artists.count) 组）", rect: CGRect(x: 240, y: 623, width: 740, height: 32), font: sysFont(23, weight: .heavy), color: ink)

            let t1 = spec.artists.filter { $0.tier == "headliner" }.map(\\.name).joined(separator: "  ·  ")
            let t2 = spec.artists.filter { $0.tier == "main" }.map(\\.name).joined(separator: "  /  ")
            let t3 = spec.artists.filter { $0.tier != "headliner" && $0.tier != "main" }.map(\\.name).joined(separator: "  ·  ")

            var fy: CGFloat = 674
            if !t1.isEmpty {
                let r1 = CGRect(x: 88, y: fy, width: 904, height: 126)
                fillRoundedWithLeftBar(cg, rect: r1, radius: 16, fill: color(255, 247, 214), barColor: crimson, barWidth: 12, stroke: ink, lineWidth: 2)
                drawText("HEADLINER · 压轴阵容", rect: CGRect(x: 118, y: fy + 18, width: 840, height: 24), font: sysFont(18, weight: .heavy), color: crimson, kern: 0.8)
                drawText(t1, rect: CGRect(x: 118, y: fy + 52, width: 850, height: 56), font: sysFont(42, weight: .black), color: ink)
                fy += 144
            }
            if !t2.isEmpty {
                let r2 = CGRect(x: 88, y: fy, width: 904, height: 112)
                fillRoundedWithLeftBar(cg, rect: r2, radius: 16, fill: tintBg, barColor: ink, barWidth: 10, stroke: rule, lineWidth: 1.5)
                drawText("MAIN STAGE · 核心阵容", rect: CGRect(x: 118, y: fy + 16, width: 840, height: 24), font: sysFont(18, weight: .heavy), color: gold, kern: 0.8)
                drawText(t2, rect: CGRect(x: 118, y: fy + 48, width: 850, height: 48), font: sysFont(31, weight: .heavy), color: ink)
                fy += 128
            }
            if !t3.isEmpty {
                let r3 = CGRect(x: 88, y: fy, width: 904, height: 104)
                fillRoundedWithLeftBar(cg, rect: r3, radius: 16, fill: tintBg, barColor: inkSoft, barWidth: 10, stroke: rule, lineWidth: 1.5)
                drawText("APPROVED LINEUP · 同批过审", rect: CGRect(x: 118, y: fy + 16, width: 840, height: 24), font: sysFont(18, weight: .heavy), color: inkSoft, kern: 0.8)
                drawText(t3, rect: CGRect(x: 118, y: fy + 46, width: 850, height: 44), font: sysFont(26, weight: .bold), color: inkSoft)
            }

            if let sample = spec.sampleFestivalSongs, !sample.isEmpty {
                let barRect = CGRect(x: 88, y: 1108, width: 904, height: 58)
                fillRounded(barRect, radius: 14, fill: tintBg, stroke: rule, lineWidth: 1.5)
                drawText("已报批代表曲目：" + sample, rect: CGRect(x: 112, y: 1123, width: 856, height: 30), font: sysFont(20, weight: .bold), color: inkSoft)
            }
        } else if spec.totalSongs > 0 {
            fillRounded(CGRect(x: 88, y: 620, width: 138, height: 36), radius: 7, fill: highlighter, stroke: ink, lineWidth: 1.5)
            drawText("★ 歌单划重点", rect: CGRect(x: 88, y: 625, width: 138, height: 26), font: sysFont(18, weight: .heavy), color: ink, align: .center)
            let hlTitle = spec.isAmendment
                ? "本次新增 & 必听代表曲目（精选 \\(spec.songs.count) 首 / 全场 \\(spec.totalSongs) 首）"
                : "报批主打曲目速览（精选 \\(spec.songs.count) 首 / 全场 \\(spec.totalSongs) 首）"
            drawText(hlTitle, rect: CGRect(x: 240, y: 623, width: 748, height: 32), font: sysFont(23, weight: .heavy), color: ink)

            let featured = Array(spec.songs.prefix(10))
            for (idx, song) in featured.enumerated() {
                let col = idx % 2
                let row = idx / 2
                let cellX: CGFloat = col == 0 ? 88 : 554
                let cellY: CGFloat = 678 + CGFloat(row) * 80
                let cellW: CGFloat = 438
                let cellH: CGFloat = 66

                if song.isNewlyAdded == true {
                    fillRounded(CGRect(x: cellX, y: cellY, width: cellW, height: cellH), radius: 12, fill: crimsonSoft, stroke: crimson.withAlphaComponent(0.32), lineWidth: 1.5)
                } else {
                    drawDashedLine(cg, from: CGPoint(x: cellX, y: cellY + cellH), to: CGPoint(x: cellX + cellW, y: cellY + cellH), color: rule, width: 1.5, dash: [6, 5])
                }

                let ord = String(format: "%02d", song.order ?? (idx + 1))
                drawText(ord, rect: CGRect(x: cellX + 12, y: cellY + 19, width: 38, height: 28), font: monoDigitFont(20, weight: .heavy), color: inkFaint)

                let isNew = song.isNewlyAdded == true
                let titleW: CGFloat = isNew ? 296 : 374
                drawText(song.displayTitle, rect: CGRect(x: cellX + 52, y: cellY + 16, width: titleW, height: 34), font: sysFont(25, weight: .bold), color: ink)

                if isNew {
                    let badgeRect = CGRect(x: cellX + cellW - 82, y: cellY + 18, width: 70, height: 30)
                    fillRounded(badgeRect, radius: 15, fill: crimson)
                    drawText("+新增", rect: CGRect(x: badgeRect.minX, y: cellY + 22, width: 70, height: 24), font: sysFont(17, weight: .heavy), color: .white, align: .center)
                }
            }

            let barRect = CGRect(x: 88, y: 1104, width: 904, height: 60)
            fillRounded(barRect, radius: 14, fill: tintBg, stroke: rule, lineWidth: 1.5)
            if spec.mode == "cover" {
                drawText("✦ 官方报批歌单共 \\(spec.totalSongs) 首 · 已收录于《开场前》审批歌单", rect: CGRect(x: 112, y: 1120, width: 690, height: 30), font: sysFont(20, weight: .bold), color: inkSoft)
                drawText("报批核验 ✓", rect: CGRect(x: 780, y: 1120, width: 190, height: 30), font: sysFont(20, weight: .heavy), color: crimson, align: .right)
            } else {
                drawText("👈 左滑看完整 \\(spec.totalSongs) 首官方报批歌单（每页 15 首，可存图打勾）", rect: CGRect(x: 112, y: 1120, width: 690, height: 30), font: sysFont(20, weight: .bold), color: inkSoft)
                let rightPageHint = spec.totalDocPages > 2 ? "全歌单 P2-\\(spec.totalDocPages) ➔" : "全歌单见 P2 ➔"
                drawText(rightPageHint, rect: CGRect(x: 780, y: 1120, width: 190, height: 30), font: sysFont(20, weight: .heavy), color: crimson, align: .right)
            }
        } else {
            fillRounded(CGRect(x: 88, y: 620, width: 156, height: 36), radius: 7, fill: highlighter, stroke: ink, lineWidth: 1.5)
            drawText("★ 政务许可摘要", rect: CGRect(x: 88, y: 625, width: 156, height: 26), font: sysFont(18, weight: .heavy), color: ink, align: .center)
            drawText("官方营业性演出准予行政许可核验", rect: CGRect(x: 258, y: 623, width: 730, height: 32), font: sysFont(23, weight: .heavy), color: ink)

            let r1 = CGRect(x: 88, y: 678, width: 904, height: 122)
            fillRoundedWithLeftBar(cg, rect: r1, radius: 16, fill: color(255, 247, 214), barColor: crimson, barWidth: 12, stroke: ink, lineWidth: 2)
            drawText("PERMIT NO. · 行政许可与来源核验", rect: CGRect(x: 118, y: 696, width: 840, height: 24), font: sysFont(18, weight: .heavy), color: crimson, kern: 0.8)
            let cleanMeta = spec.approvalMeta
                .replacingOccurrences(of: "来源：", with: "")
                .replacingOccurrences(of: " · 以现场为准", with: "")
            drawText(cleanMeta, rect: CGRect(x: 118, y: 730, width: 846, height: 48), font: sysFont(29, weight: .black), color: ink)

            let r2 = CGRect(x: 88, y: 818, width: 904, height: 114)
            fillRoundedWithLeftBar(cg, rect: r2, radius: 16, fill: tintBg, barColor: ink, barWidth: 10, stroke: rule, lineWidth: 1.5)
            drawText("LINEUP · 获批参演艺人 / 团体", rect: CGRect(x: 118, y: 836, width: 840, height: 24), font: sysFont(18, weight: .heavy), color: gold, kern: 0.8)
            let artistLine = spec.artists.isEmpty ? spec.fullShowLine : spec.artists.map(\\.name).joined(separator: "  ·  ")
            drawText(artistLine, rect: CGRect(x: 118, y: 870, width: 846, height: 44), font: sysFont(29, weight: .heavy), color: ink)

            let r3 = CGRect(x: 88, y: 950, width: 904, height: 126)
            fillRoundedWithLeftBar(cg, rect: r3, radius: 16, fill: tintBg, barColor: inkSoft, barWidth: 10, stroke: rule, lineWidth: 1.5)
            drawText("PRE-SHOW CHECKLIST · 观演前必查清单", rect: CGRect(x: 118, y: 968, width: 840, height: 24), font: sysFont(18, weight: .heavy), color: inkSoft, kern: 0.8)
            drawText("□ 身份证原件（强实名入场核验）    □ 满电充电宝 / 便携纸巾", rect: CGRect(x: 118, y: 1002, width: 846, height: 28), font: sysFont(21, weight: .bold), color: ink)
            drawText("□ 提前查好散场地铁末班车路线      □ 加入《开场前》锁屏倒计时", rect: CGRect(x: 118, y: 1036, width: 846, height: 28), font: sysFont(21, weight: .bold), color: inkSoft)

            let barRect = CGRect(x: 88, y: 1104, width: 904, height: 60)
            fillRounded(barRect, radius: 14, fill: tintBg, stroke: rule, lineWidth: 1.5)
            drawText("📄 本批次政府双公示未附曲目单 · 后续若有变更批文将自动追更", rect: CGRect(x: 112, y: 1120, width: 690, height: 30), font: sysFont(20, weight: .bold), color: inkSoft)
            drawText("政务官网可查 ✓", rect: CGRect(x: 780, y: 1120, width: 190, height: 30), font: sysFont(20, weight: .heavy), color: crimson, align: .right)
        }
    } else {
        // SETLIST CHECKLIST SHEET
        let pNum = spec.pageNumber ?? 1
        let pTot = spec.totalSetlistPages ?? 1
        drawText("\\(spec.city)站 · 报批曲目手账清单（每页 15 首）", rect: CGRect(x: 88, y: 146, width: 680, height: 26), font: sysFont(19, weight: .heavy), color: crimson, kern: 0.6)
        drawText(spec.fullShowLine, rect: CGRect(x: 88, y: 178, width: 690, height: 42), font: sysFont(31, weight: .black), color: ink)

        let counterText = String(format: "P%02d/%02d", pNum, pTot)
        drawText(counterText, rect: CGRect(x: 790, y: 146, width: 202, height: 40), font: monoDigitFont(32, weight: .black), color: ink, align: .right)
        drawText("建议收藏存图预习", rect: CGRect(x: 790, y: 188, width: 202, height: 26), font: sysFont(18, weight: .semibold), color: inkSoft, align: .right)

        ink.setFill()
        cg.fill(CGRect(x: 88, y: 230, width: 904, height: 2.0))

        var sy: CGFloat = 248
        for (idx, song) in spec.songs.prefix(15).enumerated() {
            let rowRect = CGRect(x: 88, y: sy, width: 904, height: 56)
            let isNew = song.isNewlyAdded == true
            if isNew {
                fillRounded(rowRect, radius: 12, fill: crimsonSoft, stroke: crimson.withAlphaComponent(0.35), lineWidth: 1.5)
            } else if idx % 2 == 0 {
                fillRounded(rowRect, radius: 12, fill: tintBg.withAlphaComponent(0.7))
            } else {
                drawDashedLine(cg, from: CGPoint(x: 100, y: sy + 56), to: CGPoint(x: 980, y: sy + 56), color: rule, width: 1.2, dash: [6, 5])
            }

            let chkRect = CGRect(x: 108, y: sy + 16, width: 24, height: 24)
            if isNew {
                fillRounded(chkRect, radius: 6, fill: crimson)
                drawText("★", rect: CGRect(x: 108, y: sy + 17, width: 24, height: 22), font: sysFont(15, weight: .black), color: .white, align: .center)
            } else {
                fillRounded(chkRect, radius: 6, fill: sheetBg, stroke: color(158, 148, 132), lineWidth: 2)
            }

            let ord = String(format: "%02d", song.order ?? (idx + 1))
            drawText(ord, rect: CGRect(x: 148, y: sy + 15, width: 42, height: 28), font: monoDigitFont(21, weight: .heavy), color: inkFaint)

            let hasArtist = spec.showArtistOnRow && !(song.artistName ?? "").isEmpty
            let rightReserve: CGFloat = (isNew ? 118 : 0) + (hasArtist ? 190 : 0)
            drawText(song.displayTitle, rect: CGRect(x: 200, y: sy + 12, width: 772 - rightReserve, height: 34), font: sysFont(26, weight: .bold), color: ink)

            if hasArtist, let artist = song.artistName {
                let ax: CGFloat = isNew ? 672 : 784
                drawText(artist, rect: CGRect(x: ax, y: sy + 16, width: 184, height: 26), font: sysFont(20, weight: .semibold), color: inkSoft, align: .right)
            }
            if isNew {
                let badgeRect = CGRect(x: 878, y: sy + 13, width: 96, height: 30)
                fillRounded(badgeRect, radius: 15, fill: crimson)
                drawText("本次新增", rect: CGRect(x: 878, y: sy + 17, width: 96, height: 24), font: sysFont(17, weight: .heavy), color: .white, align: .center)
            }

            sy += 61
        }

        if spec.songs.count <= 10 {
            let noteY: CGFloat = max(sy + 28, 922)
            let noteH: CGFloat = 1168 - noteY
            let noteRect = CGRect(x: 88, y: noteY, width: 904, height: noteH)
            fillRounded(noteRect, radius: 18, fill: tintBg, stroke: rule, lineWidth: 1.5)
            fillRounded(CGRect(x: 112, y: noteY + 20, width: 162, height: 32), radius: 6, fill: highlighter, stroke: ink, lineWidth: 1.5)
            drawText("★ 观演前必查清单", rect: CGRect(x: 112, y: noteY + 24, width: 162, height: 24), font: sysFont(17, weight: .heavy), color: ink, align: .center)
            drawText("建议连同歌单一起收藏，出发前逐项核对", rect: CGRect(x: 288, y: noteY + 23, width: 660, height: 26), font: sysFont(19, weight: .bold), color: inkSoft)

            let items = [
                "□  身份证原件（强实名入场核验必带）",
                "□  提前试听本页重点及新增报批曲目",
                "□  满电充电宝 / 便携纸巾 / 润喉糖",
                "□  提前查好散场地铁末班车与网约车点"
            ]
            for (i, item) in items.enumerated() {
                let cx: CGFloat = (i % 2 == 0) ? 114 : 548
                let cy: CGFloat = noteY + 74 + CGFloat(i / 2) * 44
                drawText(item, rect: CGRect(x: cx, y: cy, width: 420, height: 30), font: sysFont(20, weight: .semibold), color: ink)
            }
            if noteH >= 215 {
                drawDashedLine(cg, from: CGPoint(x: 114, y: noteY + noteH - 34), to: CGPoint(x: 964, y: noteY + noteH - 34), color: color(197, 188, 174), width: 1.4, dash: [6, 5])
                drawText("✎ 当晚最期待 / 现场惊喜安可手记：", rect: CGRect(x: 114, y: noteY + noteH - 66, width: 520, height: 26), font: sysFont(18, weight: .semibold), color: inkFaint)
            }
        }
    }

    // 4. Perforated Tear Line
    drawDashedLine(cg, from: CGPoint(x: 78, y: ripY), to: CGPoint(x: 1002, y: ripY), color: color(197, 188, 174), width: 2.0, dash: [10, 8])

    // 5. Tear-Off Stub Footer
    let logoRect = CGRect(x: 88, y: ripY + 28, width: 86, height: 34)
    fillRounded(logoRect, radius: 8, fill: crimson)
    drawText("开场前", rect: CGRect(x: 88, y: ripY + 32, width: 86, height: 26), font: sysFont(19, weight: .heavy), color: .white, align: .center)

    let maxLeftW: CGFloat = spec.mode == "wechat" ? 710 : 566
    let footerTitle = spec.mode == "cover" ? "BeforeShow · 官方过审演出封面" : "BeforeShow · 现场歌单预习与散场票根"
    drawText(footerTitle, rect: CGRect(x: 188, y: ripY + 30, width: maxLeftW - 100, height: 32), font: sysFont(24, weight: .heavy), color: ink)

    let subHook: String
    if spec.mode == "wechat" {
        subHook = "长按扫码一键加入锁屏/灵动岛倒计时 · 同步整场报批歌单"
    } else if spec.mode == "cover" {
        subHook = spec.totalSongs > 0
            ? "文旅官方行政许可公示 · 含 \\(spec.totalSongs) 首报批曲目单"
            : "文旅官方行政许可双公示 · 排期与审批场馆同步核验"
    } else {
        subHook = "免绑音乐会员试听整场报批曲目 · 演出当晚可打勾记录现场歌单"
    }
    drawText(subHook, rect: CGRect(x: 88, y: ripY + 76, width: maxLeftW, height: 28), font: sysFont(20, weight: .medium), color: inkSoft)
    drawText(spec.approvalMeta, rect: CGRect(x: 88, y: ripY + 114, width: maxLeftW, height: 26), font: sysFont(17, weight: .regular), color: inkFaint)

    if spec.mode == "wechat" && spec.qrSize > 0 {
        let qrBoxSide: CGFloat = 156
        let quietPx: CGFloat = 10
        let modPx = (qrBoxSide - quietPx * 2) / CGFloat(spec.qrSize)
        let qrBox = CGRect(x: 992 - qrBoxSide, y: ripY + 18, width: qrBoxSide, height: qrBoxSide)
        fillRounded(qrBox, radius: 14, fill: .white, stroke: ink, lineWidth: 2)
        ink.setFill()
        let chars = Array(spec.qrBits.utf8)
        let startX = qrBox.minX + quietPx
        let startY = qrBox.minY + quietPx
        for r in 0..<spec.qrSize {
            for c in 0..<spec.qrSize {
                let idx = r * spec.qrSize + c
                if idx < chars.count && chars[idx] == 49 {
                    cg.fill(CGRect(x: startX + CGFloat(c) * modPx, y: startY + CGFloat(r) * modPx, width: modPx + 0.15, height: modPx + 0.15))
                }
            }
        }
    } else if spec.mode == "cover" {
        let badgeRect = CGRect(x: 684, y: ripY + 26, width: 308, height: 114)
        fillRounded(badgeRect, radius: 22, fill: ink)
        drawText("官方过审 · 核验", rect: CGRect(x: 700, y: ripY + 48, width: 276, height: 32), font: sysFont(24, weight: .heavy), color: highlighter, align: .center)
        let subBadge = spec.totalSongs > 0 ? "含 \\(spec.totalSongs) 首报批歌单" : "\\(spec.city) · 文旅公示"
        drawText(subBadge, rect: CGRect(x: 700, y: ripY + 88, width: 276, height: 26), font: sysFont(19, weight: .semibold), color: paperBg, align: .center)
    } else {
        let ctaRect = CGRect(x: 672, y: ripY + 26, width: 320, height: 114)
        fillRounded(ctaRect, radius: 22, fill: ink)
        drawText("App Store 搜「开场前」", rect: CGRect(x: 688, y: ripY + 48, width: 288, height: 32), font: sysFont(23, weight: .heavy), color: highlighter, align: .center)
        drawText("领同款歌单 · 锁屏倒计时 ➔", rect: CGRect(x: 688, y: ripY + 88, width: 288, height: 26), font: sysFont(18, weight: .semibold), color: paperBg, align: .center)
    }

    cg.restoreGState()

    ink.setStroke()
    sheetPath.lineWidth = 2.5
    sheetPath.stroke()

    let notchL = CGRect(x: 44 - 18, y: ripY - 18, width: 36, height: 36)
    let notchR = CGRect(x: 1036 - 18, y: ripY - 18, width: 36, height: 36)
    fillRounded(notchL, radius: 18, fill: paperBg, stroke: ink, lineWidth: 2.5)
    fillRounded(notchR, radius: 18, fill: paperBg, stroke: ink, lineWidth: 2.5)
    paperBg.setFill()
    cg.fill(CGRect(x: 0, y: ripY - 22, width: 43, height: 44))
    cg.fill(CGRect(x: 1037, y: ripY - 22, width: 43, height: 44))

    NSGraphicsContext.restoreGraphicsState()

    let encodedData: Data?
    if spec.outputFormat == "jpeg" {
        encodedData = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.82])
    } else {
        encodedData = rep.representation(using: .png, properties: [:])
    }
    guard let outData = encodedData else {
        throw NSError(domain: "PosterRenderer", code: 2)
    }
    try outData.write(to: URL(fileURLWithPath: spec.outPath))
}

let specPath = CommandLine.arguments[1]
let data = try Data(contentsOf: URL(fileURLWithPath: specPath))
let specs = try JSONDecoder().decode([PosterSpec].self, from: data)
for spec in specs {
    try renderSpec(spec)
}
`;

async function renderViaPlaywright(chromium, shows, { outputDir, mode }) {
  const browser = await chromium.launch({ headless: true });
  const results = [];
  try {
    const context = await browser.newContext({
      viewport: { width: 1080, height: 1440 },
      deviceScaleFactor: 2,
    });
    const page = await context.newPage();

    for (const show of shows) {
      const pages = buildApprovedShowPosterPages(show, { mode });
      const files = [];
      for (const item of pages) {
        await page.setContent(item.html, { waitUntil: "load" });
        const outPath = path.join(outputDir, item.fileName);
        await page.screenshot({ path: outPath, type: "png" });
        files.push(outPath);
      }
      results.push({
        id: show._id,
        mode,
        shareUrl: pages[0].shareUrl,
        pageCount: pages.length,
        files,
      });
    }
    await context.close();
  } finally {
    await browser.close();
  }
  return results;
}

const AVATAR_CACHE_DIR = path.join(os.tmpdir(), "beforeshow-artist-avatars");

async function ensureLocalAvatarFiles(shows) {
  await fs.mkdir(AVATAR_CACHE_DIR, { recursive: true });
  const urls = Array.from(
    new Set(
      shows
        .map(s => (typeof s.artistAvatarURL === "string" ? s.artistAvatarURL.trim() : ""))
        .filter(u => /^https?:\/\//i.test(u))
    )
  );
  const pathByUrl = new Map();
  let idx = 0;
  async function worker() {
    while (idx < urls.length) {
      const url = urls[idx++];
      const key = Buffer.from(url).toString("base64url").slice(-40);
      const localPath = path.join(AVATAR_CACHE_DIR, `${key}.jpg`);
      try {
        await fs.access(localPath);
        pathByUrl.set(url, localPath);
        continue;
      } catch {}
      try {
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 8000);
        const res = await fetch(url, { signal: controller.signal });
        clearTimeout(timer);
        if (res.ok) {
          const buf = Buffer.from(await res.arrayBuffer());
          if (buf.length > 1000) {
            await fs.writeFile(localPath, buf);
            pathByUrl.set(url, localPath);
          }
        }
      } catch {
        // fallback cleanly to non-avatar rendering
      }
    }
  }
  await Promise.all(Array.from({ length: Math.min(8, Math.max(1, urls.length)) }, worker));
  return pathByUrl;
}

async function renderViaMacCoreGraphics(shows, { outputDir, mode }) {
  const avatarPathByUrl = await ensureLocalAvatarFiles(shows);
  const tmpDir = await fs.mkdtemp(path.join(os.tmpdir(), "bs-cg-poster-"));
  const swiftPath = path.join(tmpDir, "render.swift");
  const specsPath = path.join(tmpDir, "specs.json");

  const specs = [];
  const results = [];

  for (const show of shows) {
    const pages = buildApprovedShowPosterPages(show, { mode });
    const shareUrl = pages[0]?.shareUrl || encodeApprovedShowShareUrl(show);
    const qr = mode === "wechat" ? encodeQrMatrix(shareUrl) : { size: 0, modules: [] };
    const qrBits = qr.modules.map(row => Array.from(row).join("")).join("");

    const isAmendment = show.approvalType === "amendment";
    const isFestival = show.eventCategory === "festival" || (show.artists?.length ?? 0) >= 3;
    const totalSongs = Array.isArray(show.setlist) ? show.setlist.length : 0;
    const featuredSongs = selectFeaturedSongs(show.setlist || [], 10);
    const { kicker, heroLine1, heroLine2 } = deriveCoverHero(show);
    const totalDocPages = pages.length;
    const totalSetlistPages = Math.max(1, pages.length - 1);
    const sampleFestivalSongs = isFestival && Array.isArray(show.setlist) && show.setlist.length > 0
      ? `${show.setlist.slice(0, 5).map(s => `《${s.title}》`).join(" ")}${show.setlist.length > 5 ? ` 等 ${show.setlist.length} 首` : ""}`
      : null;

    const mapSong = s => ({
      order: s.order ?? null,
      displayTitle: formatDisplaySongTitle(s),
      artistName: s.artistName || null,
      isNewlyAdded: Boolean(s.isNewlyAdded),
    });

    const files = [];
    for (const page of pages) {
      const outPath = path.join(outputDir, page.fileName);
      files.push(outPath);
      const isCover = page.kind === "cover";
      const pageIdx = (page.pageNumber ?? 1) - 1;
      const pageTag = `SETLIST ${String(page.pageNumber || 1).padStart(2, "0")} / ${String(totalSetlistPages).padStart(2, "0")}`;

      specs.push({
        kind: page.kind,
        mode,
        outPath,
        mastheadLeft: isCover ? "开场前快报 · BEFORESHOW EXPRESS" : `官方报批歌单手账 · ${pageTag}`,
        mastheadRight: isCover
          ? (totalDocPages > 1 ? `1 / ${totalDocPages} · 左滑看全歌单 ➔` : `${show.city || "全国"} · 过审快报`)
          : `${(page.pageNumber || 1) + 1} / ${totalDocPages} · 共 ${totalSongs} 首可存图打勾`,
        kicker,
        heroLine1,
        heroLine2,
        fullShowLine: isCover && isAmendment && show.amendmentSummary
          ? `${show.name}（${show.amendmentSummary}）`
          : show.name,
        city: show.city || "全国",
        dateText: formatDateRange(show),
        approvalDate: show.approvalDate || "近期公示",
        venueLine: formatVenueDisplay(show),
        venueAddress: show.venueAddress || null,
        approvalMeta: `来源：${show.approvalSourcePlatform || "文旅审批公示"} · ${show.approvalNo || ""} · 以现场为准`,
        isAmendment,
        isFestival,
        showArtistOnRow: (show.artists?.length ?? 0) > 1,
        artists: show.artists || [],
        songs: isCover
          ? featuredSongs.map(mapSong)
          : (show.setlist || []).slice(pageIdx * 15, (pageIdx + 1) * 15).map(mapSong),
        sampleFestivalSongs,
        totalSongs,
        totalDocPages,
        pageNumber: page.pageNumber || null,
        totalSetlistPages: isCover ? null : totalSetlistPages,
        qrSize: qr.size,
        qrBits,
        outputFormat: "png",
        outputScale: 1.0,
        artistAvatarPath: (show.artistAvatarURL && avatarPathByUrl.get(show.artistAvatarURL)) || null,
      });
    }

    results.push({
      id: show._id,
      mode,
      shareUrl,
      pageCount: pages.length,
      files,
    });
  }

  try {
    await fs.writeFile(swiftPath, MACOS_COREGRAPHICS_RENDERER_SWIFT, "utf8");
    await fs.writeFile(specsPath, JSON.stringify(specs), "utf8");
    await execFileAsync("/usr/bin/swift", [swiftPath, specsPath], {
      env: {
        ...process.env,
        CLANG_MODULE_CACHE_PATH: path.join(os.tmpdir(), "bs-clang-cache"),
      },
    });
  } finally {
    await fs.rm(tmpDir, { recursive: true, force: true });
  }

  return results;
}

export async function renderApprovedShowCovers(
  showsInput,
  { outputDir, scale = 2 / 3 } = {}
) {
  if (process.platform !== "darwin") {
    throw new Error("renderApprovedShowCovers requires macOS CoreGraphics.");
  }
  const shows = Array.isArray(showsInput) ? showsInput : [showsInput];
  await fs.mkdir(outputDir, { recursive: true });
  const avatarPathByUrl = await ensureLocalAvatarFiles(shows);

  const tmpDir = await fs.mkdtemp(path.join(os.tmpdir(), "bs-cg-cover-"));
  const swiftPath = path.join(tmpDir, "render.swift");
  const specsPath = path.join(tmpDir, "specs.json");

  const specs = [];
  const results = [];

  for (const show of shows) {
    const isAmendment = show.approvalType === "amendment";
    const isFestival = show.eventCategory === "festival" || (show.artists?.length ?? 0) >= 3;
    const totalSongs = Array.isArray(show.setlist) ? show.setlist.length : 0;
    const featuredSongs = selectFeaturedSongs(show.setlist || [], 10);
    const { kicker, heroLine1, heroLine2 } = deriveCoverHero(show);
    const sampleFestivalSongs = isFestival && Array.isArray(show.setlist) && show.setlist.length > 0
      ? `${show.setlist.slice(0, 5).map(s => `《${s.title}》`).join(" ")}${show.setlist.length > 5 ? ` 等 ${show.setlist.length} 首` : ""}`
      : null;

    const mapSong = s => ({
      order: s.order ?? null,
      displayTitle: formatDisplaySongTitle(s),
      artistName: s.artistName || null,
      isNewlyAdded: Boolean(s.isNewlyAdded),
    });

    const outPath = path.join(outputDir, `${show._id}.jpg`);
    specs.push({
      kind: "cover",
      mode: "cover",
      outPath,
      mastheadLeft: "开场前快报 · BEFORESHOW EXPRESS",
      mastheadRight: `${show.city || "全国"} · 文旅核验`,
      kicker,
      heroLine1,
      heroLine2,
      fullShowLine: isAmendment && show.amendmentSummary
        ? `${show.name}（${show.amendmentSummary}）`
        : show.name,
      city: show.city || "全国",
      dateText: formatDateRange(show),
      approvalDate: show.approvalDate || "近期公示",
      venueLine: formatVenueDisplay(show),
      venueAddress: show.venueAddress || null,
      approvalMeta: `来源：${show.approvalSourcePlatform || "文旅审批公示"} · ${show.approvalNo || ""} · 以现场为准`,
      isAmendment,
      isFestival,
      showArtistOnRow: (show.artists?.length ?? 0) > 1,
      artists: show.artists || [],
      songs: featuredSongs.map(mapSong),
      sampleFestivalSongs,
      totalSongs,
      totalDocPages: 1,
      pageNumber: null,
      totalSetlistPages: null,
      qrSize: 0,
      qrBits: "",
      outputFormat: "jpeg",
      outputScale: scale,
      artistAvatarPath: (show.artistAvatarURL && avatarPathByUrl.get(show.artistAvatarURL)) || null,
    });
    results.push({ id: show._id, outPath });
  }

  try {
    await fs.writeFile(swiftPath, MACOS_COREGRAPHICS_RENDERER_SWIFT, "utf8");
    await fs.writeFile(specsPath, JSON.stringify(specs), "utf8");
    await execFileAsync("/usr/bin/swift", [swiftPath, specsPath], {
      env: {
        ...process.env,
        CLANG_MODULE_CACHE_PATH: path.join(os.tmpdir(), "bs-clang-cache"),
      },
    });
  } finally {
    await fs.rm(tmpDir, { recursive: true, force: true });
  }

  return results;
}

export async function renderApprovedShowPosters(
  showsInput,
  { outputDir = "/tmp/beforeshow-posters", mode = "xhs" } = {}
) {
  const normalizedMode = mode === "wechat" ? "wechat" : "xhs";
  const shows = Array.isArray(showsInput) ? showsInput : [showsInput];
  await fs.mkdir(outputDir, { recursive: true });

  let chromium = null;
  try {
    ({ chromium } = await import("playwright"));
  } catch {
    chromium = null;
  }

  if (chromium) {
    try {
      return await renderViaPlaywright(chromium, shows, { outputDir, mode: normalizedMode });
    } catch (err) {
      if (process.platform !== "darwin") throw err;
    }
  }
  if (process.platform === "darwin") {
    return renderViaMacCoreGraphics(shows, { outputDir, mode: normalizedMode });
  }
  throw new Error("Playwright is not installed; run `npm install` in apps/web first.");
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const args = process.argv.slice(2);
  const outIdx = args.indexOf("--out");
  const modeIdx = args.indexOf("--mode");
  const outputDir = outIdx !== -1 && args[outIdx + 1] ? args[outIdx + 1] : "/tmp/beforeshow-posters";
  const mode = modeIdx !== -1 && args[modeIdx + 1] ? args[modeIdx + 1] : "xhs";
  const skipIndexes = new Set();
  if (outIdx !== -1) { skipIndexes.add(outIdx); skipIndexes.add(outIdx + 1); }
  if (modeIdx !== -1) { skipIndexes.add(modeIdx); skipIndexes.add(modeIdx + 1); }
  const inputFiles = args.filter((_, i) => !skipIndexes.has(i));

  if (inputFiles.length === 0) {
    console.error("Usage: node scripts/poster-renderer/renderPoster.mjs <fixture.json...> [--out /tmp/beforeshow-posters] [--mode xhs|wechat]");
    process.exit(1);
  }

  const shows = await Promise.all(
    inputFiles.map(async file => JSON.parse(await fs.readFile(path.resolve(file), "utf8")))
  );
  const rendered = await renderApprovedShowPosters(shows, { outputDir, mode });
  console.log(JSON.stringify(rendered, null, 2));
}
