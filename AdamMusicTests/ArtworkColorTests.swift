import UIKit
import XCTest
@testable import AdamMusic

final class ArtworkColorTests: XCTestCase {
    private func image(_ color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20), format: format).image { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
    }

    private func hsb(_ c: UIColor) -> (h: CGFloat, s: CGFloat, b: CGFloat) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (h, s, b)
    }

    func testWhiteCoverGivesWhiteBars() throws {
        let color = ArtworkColor.accent(try XCTUnwrap(ArtworkColor.average(of: image(.white))))
        let v = hsb(color)
        XCTAssertLessThan(v.s, 0.05)
        XCTAssertGreaterThan(v.b, 0.95)
    }

    func testDarkPurpleCoverGivesVisiblePurpleBars() throws {
        let purple = UIColor(red: 0.3, green: 0.1, blue: 0.4, alpha: 1)
        let color = ArtworkColor.accent(try XCTUnwrap(ArtworkColor.average(of: image(purple))))
        let v = hsb(color), original = hsb(purple)
        XCTAssertEqual(v.h, original.h, accuracy: 0.03)
        XCTAssertGreaterThanOrEqual(v.b, 0.85)
        XCTAssertGreaterThan(v.s, 0.5)
    }

    func testAverageMixesHalves() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let split = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2), format: format).image { ctx in
            UIColor.red.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 2))
            UIColor.blue.setFill(); ctx.fill(CGRect(x: 1, y: 0, width: 1, height: 2))
        }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        try XCTUnwrap(ArtworkColor.average(of: split)).getRed(&r, green: &g, blue: &b, alpha: &a)
        XCTAssertEqual(r, b, accuracy: 0.15)
        XCTAssertLessThan(g, 0.1)
    }
}
