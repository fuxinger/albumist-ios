import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// How the drag to select decides that it begins (Z145), in the shared grid (`PhotoGridSourceTests`).
extension PhotoGridSourceTests {
    /// UIKit asked whether the drag begins while its translation still read 0, 0, also on a clear
    /// sideways drag (three red UI runs): the recognizer reads its finger itself, before UIKit's
    /// handling of each touch, which may ask at once; UIKit's translation decides, else that own
    /// reading, else the finger's speed, else whether the page scrolls
    /// (`PhotoGridDrag.startsSelection(translation:own:velocity:scrolling:)`); the range begins
    /// where the finger touched by the same reading (`PhotoGridDrag.movedSinceTouch`).
    @Test func aDragReadsItsFingerItself() throws {
        let recognizer = "final class PhotoGridSelectRecognizer"
        let begins = Self.squeezed(try Self.body([recognizer, "func gestureRecognizerShouldBegin("], in: Self.recognizers))
        #expect(begins.contains("letmoved=translation(in:nil),own=ownMove(),speed=velocity(in:nil),scrolls=pageScrolls()"), "\(begins)")
        #expect(begins.contains("PhotoGridDrag.startsSelection(translation:Self.move(moved),own:Self.move(own),"
                                + "velocity:Self.move(speed),scrolling:scrolls)"), "\(begins)")
        for (phase, first) in [("touchesBegan", "iffinger==nil,lettouch=touches.first{finger=touchtouchedAt=touch.location(in:nil)"),
                               ("touchesMoved", "ifletfinger,touches.contains(finger){fingerAt=finger.location(in:nil)moves+=1}"),
                               ("touchesEnded", "lift(touches)"), ("touchesCancelled", "lift(touches)")] {
            let body = Self.squeezed(try Self.body([recognizer, "override func \(phase)("], in: Self.recognizers))
            #expect(body.hasPrefix("{" + first) && body.hasSuffix("super.\(phase)(touches,with:event)}"), "\(phase): \(body)")
        }
        let reset = Self.squeezed(try Self.body([recognizer, "override func reset("], in: Self.recognizers))
        #expect(reset == "{super.reset()finger=niltouchedAt=nilfingerAt=nilmoves=0lifted=false}", "\(reset)")
        let since = Self.squeezed(try Self.body([recognizer, "func moved()"], in: Self.recognizers))
        #expect(since.contains("PhotoGridDrag.movedSinceTouch(translation:Self.move(translation(in:nil)),own:Self.move(ownMove()))"),
                "\(since)")
        let scrolls = Self.squeezed(try Self.body([recognizer, "private func pageScrolls("], in: Self.recognizers))
        #expect(scrolls.contains("sequence(first:view,next:\\.superview).lazy.compactMap({$0as?UIScrollView}).first"), "\(scrolls)")
        #expect(scrolls.hasSuffix("returnscroll.isDragging||scroll.isDecelerating}"), "\(scrolls)")
    }
}
