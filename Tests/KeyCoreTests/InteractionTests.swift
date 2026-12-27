import XCTest
import CoreGraphics
@testable import KeyCore

final class InteractionTests:XCTestCase {
    func testDelayedChatHitOnlyAfterAnUnconsumedClick() {
        let chat = ChatGPTBindings.bundleID
        var click = Press(at:.zero,time:1)
        XCTAssertFalse(click.canRecheckControl(in:chat,now:1.01))
        XCTAssertTrue(click.canResolveBeforeRelease(in:chat,now:1.019))
        XCTAssertFalse(click.canResolveBeforeRelease(in:"com.google.Chrome",now:1.019))
        click.release(at:CGPoint(x:1,y:2),time:1.1)
        XCTAssertFalse(click.canResolveBeforeRelease(in:chat,now:1.112))
        XCTAssertFalse(click.canRecheckControl(in:"com.google.Chrome",now:1.112))
        XCTAssertTrue(click.canRecheckControl(in:chat,now:1.112))
        XCTAssertTrue(click.canRecheckControl(in:chat,now:1.195))
        XCTAssertFalse(click.canRecheckControl(in:chat,now:1.90))
        XCTAssertTrue(click.accept(now:1.21,menu:false))
        XCTAssertFalse(click.canRecheckControl(in:chat,now:1.22))
        var drag = Press(at:.zero,time:1)
        drag.release(at:CGPoint(x:30,y:5),time:1.1)
        XCTAssertFalse(drag.canRecheckControl(in:chat,now:1.12))
        var hold = Press(at:.zero,time:1)
        hold.release(at:.zero,time:2.6)
        XCTAssertFalse(hold.canRecheckControl(in:chat,now:2.612))
    }
    func testReleaseRequiredAndOnlyOneHintPerClick() {
        var press = Press(at:.zero,time:10)
        XCTAssertFalse(press.accept(now:10,menu:false))
        press.release(at:CGPoint(x:3,y:4),time:10.1)
        XCTAssertTrue(press.accept(now:10.2,menu:false))
        XCTAssertFalse(press.accept(now:10.21,menu:true))
    }
    func testDragAndMenuTracking() {
        var gesture = Press(at:.zero,time:10)
        gesture.release(at:CGPoint(x:53,y:100),time:12)
        XCTAssertFalse(gesture.accept(now:12,menu:false))
        XCTAssertFalse(gesture.accept(now:12,menu:true))
        XCTAssertFalse(gesture.accept(now:12,menu:true,frame:CGRect(x:20,y:40,width:200,height:24)))
        XCTAssertTrue(gesture.accept(now:12.05,menu:true,frame:CGRect(x:20,y:90,width:200,height:24)))
    }
    func testStaleReleaseAndLongClicks() {
        var late = Press(at:.zero,time:10)
        late.release(at:.zero,time:10.1)
        XCTAssertFalse(late.accept(now:11.4,menu:false))
        var hold = Press(at:.zero,time:10)
        hold.release(at:.zero,time:17)
        XCTAssertFalse(hold.accept(now:17.1,menu:false))
    }
    func testDisplayCoordinatesAndEdges() {
        XCTAssertEqual(HintPlacement.screenPoint(CGPoint(x:-650,y:-50),primaryTop:982),CGPoint(x:-650,y:1032))
        for display in [CGRect(x:0,y:69,width:1512,height:888),CGRect(x:-1920,y:-580,width:1920,height:1080),
                        CGRect(x:210,y:982,width:1080,height:1500)] {
            for x in [display.minX,display.midX,display.maxX-1] {
                for y in [display.minY,display.midY,display.maxY-1] {
                    let point = CGPoint(x:x,y:y)
                    for centered in [true,false] {
                        let frame = HintPlacement.frame(at:point,size:CGSize(width:301,height:65),
                                                        visible:display,centered:centered)
                        XCTAssertTrue(display.contains(frame))
                        if !centered { XCTAssertFalse(frame.contains(point)) }
                        if centered { XCTAssertEqual(frame.midX,display.midX,accuracy:1) }
                    }
                }
            }
        }
    }
}
