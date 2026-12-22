import CoreGraphics
import KolomCore

func stripGapChecks() throws {
    let start = StripGap.current
    defer { StripGap.use(start) }
    func area(_ gap: StripGap) -> CGRect {
        let g = gap.rawValue
        return CGRect(x: 48 + g, y: 30 + g, width: 1872 - 2 * g, height: 1050 - 2 * g)
    }
    StripGap.use(.standard)
    let standard = area(.standard)
    let half = ColumnShare.half.width(viewport: standard.width)
    let third = ColumnShare.third.width(viewport: standard.width), rest = ColumnShare.twoThirds.width(viewport: standard.width)
    var strip = Workspace(
        columns: [half, half, third, rest, standard.width].enumerated().map { Column(width: $1, tiles: [Tile("w\($0)")]) })
    strip.columns[0].ownWidth = 700
    strip.offset = 2 * (half + 16)
    let original = strip
    for gap in [StripGap.narrow, .wide] {
        let old = StripGap.width
        let before = area(StripGap.current).width
        StripGap.use(gap)
        let now = area(gap)
        strip.regap(from: old, to: gap.rawValue, viewport: before, newViewport: now.width)
        let frames = strip.frames(in: now)
        // The third and two thirds are in view and still fill it from edge to edge.
        XCTAssertTrue(abs(frames["w2"]!.minX - now.minX) < 0.01 && abs(frames["w3"]!.maxX - now.maxX) < 0.01)
        XCTAssertTrue(abs(frames["w3"]!.minX - frames["w2"]!.maxX - gap.rawValue) < 0.01)
        XCTAssertTrue(abs(strip.columns[0].width - ColumnShare.half.width(viewport: now.width)) < 0.01)
        XCTAssertTrue(abs(strip.columns[4].width - now.width) < 0.01)
    }
    // Back to the standard gaps, everything is as it was.
    StripGap.use(.standard)
    strip.regap(from: StripGap.wide.rawValue, to: 16, viewport: area(.wide).width, newViewport: standard.width)
    XCTAssertTrue(zip(strip.columns, original.columns).allSatisfy { abs($0.width - $1.width) < 0.01 })
    XCTAssertTrue(abs(strip.columns[0].ownWidth! - 700) < 0.01 && abs(strip.offset - original.offset) < 0.01)
    print("PASS: columns keep their share of the screen when the gaps change")
}
