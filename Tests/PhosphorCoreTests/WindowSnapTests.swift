import Foundation
import Testing
@testable import PhosphorCore

@Suite struct WindowSnapTests {
    let screen = SnapRect(x: 0, y: 25, width: 1440, height: 875) // visibleFrame-like
    let cfg = SnapConfig(threshold: 14, gap: 4)

    @Test func optionBypassSkipsSnap() {
        let f = SnapRect(x: 3, y: 26, width: 300, height: 200)
        let out = WindowSnap.snap(f, visibleScreen: screen, companions: [], config: cfg, bypass: true)
        #expect(out == f)
    }

    @Test func snapsToScreenEdgesWithGap() {
        let f = SnapRect(x: 2, y: 28, width: 300, height: 200)
        let out = WindowSnap.snap(f, visibleScreen: screen, companions: [], config: cfg)
        #expect(abs(out.minX - (screen.minX + 4)) < 0.01)
        #expect(abs(out.minY - (screen.minY + 4)) < 0.01)
    }

    @Test func snapsToCompanionAdjacentAndAligned() {
        let companion = SnapRect(x: 100, y: 200, width: 280, height: 360)
        // Just to the right of the companion, slightly vertically offset.
        let f = SnapRect(x: companion.maxX + 10, y: companion.minY + 8, width: 300, height: 200)
        let out = WindowSnap.snap(f, visibleScreen: screen, companions: [companion], config: cfg)
        #expect(abs(out.minX - (companion.maxX + 4)) < 0.01)
        #expect(abs(out.minY - companion.minY) < 0.01)
    }

    @Test func snapsRightEdgeToCompanionLeft() {
        let companion = SnapRect(x: 500, y: 100, width: 200, height: 300)
        let f = SnapRect(x: 190, y: 100, width: 300, height: 180) // maxX = 490, 10pt gap to 500
        let out = WindowSnap.snap(f, visibleScreen: screen, companions: [companion], config: cfg)
        #expect(abs(out.maxX - (companion.minX - 4)) < 0.01)
    }

    @Test func aTallPanelAt35PercentIsNotPulledUp() {
        let screen = SnapRect(x: 0, y: 25, width: 1440, height: 800)
        let height = screen.height - 16
        let y = screen.minY + (screen.height - height) * 0.35
        let proposed = SnapRect(x: 400, y: y, width: 320, height: height)
        let pointer = (x: proposed.midX, y: proposed.midY)
        let out = PanelDrag.released(proposed, screen: screen, pointer: pointer)
        #expect(abs(out.y - y) < 2)
    }

    @Test func snapEngagesWithinTenPointsAndNotBeyond() {
        let screen = SnapRect(x: 0, y: 0, width: 1000, height: 800)
        let beyond = SnapRect(x: 12, y: 200, width: 200, height: 100)
        let held = PanelDrag.released(beyond, screen: screen, pointer: (x: 20, y: 250))
        #expect(abs(held.x - 12) < 0.01)
        let close = SnapRect(x: 9, y: 200, width: 200, height: 100)
        let snapped = PanelDrag.released(close, screen: screen, pointer: (x: 9, y: 250))
        #expect(abs(snapped.minX - (screen.minX + SnapConfig().gap)) < 0.01)
        let midDrag = PanelDrag.moving(close, screen: screen)
        #expect(abs(midDrag.x - 9) < 0.01)
    }

    @Test func aDockInsetDoesNotPushAFlushLeftDropInward() {
        let display = SnapRect(x: 0, y: 0, width: 2056, height: 1117)
        let visible = SnapRect(x: 159, y: 50, width: 1800, height: 1000)
        let bounds = EdgeDock.dragScreen(display: display, visible: visible)
        let dropped = SnapRect(x: 0, y: 150, width: 438, height: 1000)
        let kept = PanelFrame.inside(dropped, screen: bounds, edge: nil)
        #expect(abs(kept.x) < 0.01)
        #expect(abs(kept.y - 150) < 0.01)
        let clamped = PanelFrame.inside(dropped, screen: visible, edge: nil)
        #expect(abs(clamped.x - 159) < 0.01)
    }

    @Test func aFlushPanelDoesNotHideUnlessThePointerIsOnThatEdge() {
        let screen = SnapRect(x: 0, y: 0, width: 1440, height: 900)
        let flush = SnapRect(x: 0, y: 200, width: 320, height: 400)
        #expect(EdgeDock.armsHide(frame: flush, pointerX: 700, pointerY: 400, screen: screen) == nil)
        #expect(EdgeDock.armsHide(frame: flush, pointerX: 6, pointerY: 400, screen: screen) == .left)
        let right = SnapRect(x: screen.maxX - 320, y: 200, width: 320, height: 200)
        #expect(EdgeDock.armsHide(frame: right, pointerX: screen.maxX - 4, pointerY: 300, screen: screen) == .right)
        let away = SnapRect(x: 80, y: 80, width: 320, height: 200)
        #expect(EdgeDock.armsHide(frame: away, pointerX: 200, pointerY: 180, screen: screen) == nil)
    }

    @Test func aReleaseTwelvePointsUnderTheMenuBarStaysThere() {
        let screen = SnapRect(x: 0, y: 25, width: 1440, height: 800)
        let height = 360.0
        let y = screen.maxY - height - 12
        let proposed = SnapRect(x: 400, y: y, width: 320, height: height)
        // The pointer is on the title bar, 14pt under the menu bar, not in the edge band.
        let pointer = (x: proposed.midX, y: screen.maxY - 14)
        let out = PanelDrag.released(proposed, screen: screen, pointer: pointer)
        #expect(abs(out.y - y) < 2)
    }

    @Test func aVerticalMoveStaysPutUntilRelease() {
        let screen = SnapRect(x: 0, y: 25, width: 1440, height: 800)
        let mid = SnapRect(x: 400, y: 300, width: 320, height: 200)
        let moving = PanelDrag.moving(mid, screen: screen)
        #expect(abs(moving.y - 300) < 0.01)
        #expect(abs(moving.x - 400) < 0.01)
        let released = PanelDrag.released(mid, screen: screen)
        #expect(abs(released.y - 300) < 0.01)
        let nearBottom = SnapRect(x: 400, y: 30, width: 320, height: 200)
        let snapped = PanelDrag.released(nearBottom, screen: screen)
        #expect(abs(snapped.minY - (screen.minY + 4)) < 0.01)
        let nearSide = SnapRect(x: 2, y: 300, width: 320, height: 200)
        let side = PanelDrag.moving(nearSide, screen: screen)
        #expect(abs(side.x - 2) < 0.01)
    }

    @Test func doesNotSnapOutsideThreshold() {
        let companion = SnapRect(x: 100, y: 200, width: 200, height: 200)
        let f = SnapRect(x: 400, y: 500, width: 200, height: 150)
        let out = WindowSnap.snap(f, visibleScreen: screen, companions: [companion], config: cfg)
        #expect(out == f)
    }
}

@Suite struct EdgeDockTests {
    let screen = SnapRect(x: 0, y: 25, width: 1440, height: 875)

    @Test func aPanelOnTheRightEdgeTucksAndPeeksFromOutside() {
        let home = SnapRect(x: screen.maxX - 4 - 330, y: 400, width: 330, height: 512)
        #expect(EdgeDock.edge(of: home, on: screen) == .right)
        let strip = EdgeDock.strip(home, edge: .right, screen: screen)
        #expect(abs(strip.maxX - screen.maxX) < 0.01)
        #expect(strip.width == EdgeDock.thickness)
        #expect(strip.height == home.height)
        let open = EdgeDock.expanded(home, edge: .right, screen: screen)
        #expect(abs(open.maxX - screen.maxX) < 0.01)
        #expect(open.width == 330)
        let near = EdgeDock.onWall(x: screen.maxX - 10, y: home.midY, edge: .right, screen: screen, span: home)
        #expect(!near)
        let wall = EdgeDock.onWall(x: screen.maxX - 1, y: home.midY, edge: .right, screen: screen, span: home)
        #expect(wall)
        let far = EdgeDock.onWall(x: screen.minX + 40, y: home.midY, edge: .right, screen: screen, span: home)
        #expect(!far)
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(!EdgeDock.dwellReady(since: now, now: now.addingTimeInterval(0.05)))
        #expect(EdgeDock.dwellReady(since: now, now: now.addingTimeInterval(0.2)))
        #expect(EdgeDock.edge(of: SnapRect(x: 200, y: 200, width: 330, height: 400), on: screen) == nil)
    }

    @Test func aFullHeightRestoreDoesNotSitOnAnEdgeAndAClickIsNotADrag() {
        let tall = SnapRect(x: 0, y: 25, width: 1440, height: 800)
        let saved = SnapRect(x: 80, y: tall.minY, width: 330, height: 1290)
        let fitted = EdgeDock.restoredFrame(saved, on: tall)
        #expect(EdgeDock.edge(of: fitted, on: tall) == nil)
        #expect(fitted.height < tall.height - 18)
        let parked = SnapRect(x: tall.maxX - 4 - 330, y: 400, width: 330, height: 512)
        #expect(EdgeDock.restoredFrame(parked, on: tall) == parked)
        #expect(!EdgeDock.isDockDrag(fromX: 10, fromY: 10, toX: 12, toY: 11))
        #expect(EdgeDock.isDockDrag(fromX: 10, fromY: 10, toX: 30, toY: 10))
    }

    @Test func theMeasuredSliversSlideInsideAndAnOnScreenMacBookStays() {
        let mini = SnapRect(x: 0, y: 0, width: 3200, height: 1800)
        let miniOpen = PanelFrame.inside(SnapRect(x: 3186, y: 80, width: 240, height: 1621), screen: mini)
        #expect(miniOpen.x <= 2960)
        #expect(miniOpen.y == 80)
        #expect(miniOpen.width == 240)
        #expect(miniOpen.height == 1621)
        #expect(miniOpen.maxX <= mini.maxX + 0.01)
        #expect(miniOpen.minX >= mini.minX)

        let studio = SnapRect(x: 0, y: 0, width: 1920, height: 1080)
        let studioOpen = PanelFrame.inside(SnapRect(x: 1906, y: 334, width: 240, height: 509), screen: studio)
        #expect(studioOpen.x <= 1680)
        #expect(studioOpen.y == 334)
        #expect(studioOpen.maxX <= studio.maxX + 0.01)

        let macBook = SnapRect(x: 0, y: 0, width: 1728, height: 1117)
        let passed = SnapRect(x: 1312, y: 709, width: 240, height: 140)
        #expect(PanelFrame.inside(passed, screen: macBook) == passed)
    }

    @Test func dockLogCreatesTheFileAndReportsAFailure() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("phosphor-dock-\(UUID().uuidString)")
        let dir = root.appendingPathComponent("Library/Application Support/Phosphor")
        #expect(DockLog.write("launch frame=(1680,334,240,509)", directory: dir) == nil)
        let text = try String(contentsOf: dir.appendingPathComponent("dock.log"), encoding: .utf8)
        #expect(text.contains("launch frame=(1680,334,240,509)"))
        let blocker = root.appendingPathComponent("not-a-directory")
        try Data("x".utf8).write(to: blocker)
        let failure = DockLog.write("nope", directory: blocker.appendingPathComponent("Phosphor"))
        #expect(failure != nil)
    }

    @Test func measuredFramesFromTheThreeMacsLandInsideTheScreen() {
        let mini = SnapRect(x: 1920, y: 0, width: 1280, height: 1800)
        let miniSliver = EdgeDock.fitted(SnapRect(x: 3186, y: 80, width: 240, height: 1621), edge: .right, screen: mini)
        #expect(abs(miniSliver.x - 2960) < 0.01)
        #expect(miniSliver.width == 240)
        #expect(miniSliver.height == 1621)
        #expect(miniSliver.maxX <= mini.maxX + 0.01)
        #expect(miniSliver.minX >= mini.minX)
        let miniDragged = EdgeDock.fitted(SnapRect(x: 3070, y: 80, width: 240, height: 1621), edge: .right, screen: mini)
        #expect(abs(miniDragged.x - 2960) < 0.01)
        #expect(miniDragged.maxX <= mini.maxX + 0.01)

        let studio = SnapRect(x: 0, y: 0, width: 1920, height: 1080)
        let studioFit = EdgeDock.fitted(SnapRect(x: 1906, y: 334, width: 240, height: 509), edge: .right, screen: studio)
        #expect(abs(studioFit.x - 1680) < 0.01)
        #expect(studioFit.y == 334)
        #expect(studioFit.width == 240)
        #expect(studioFit.height == 509)
        #expect(studioFit.maxX <= studio.maxX + 0.01)

        let macBook = SnapRect(x: 0, y: 0, width: 2006, height: 1000)
        let macFit = EdgeDock.fitted(SnapRect(x: 1992, y: 39, width: 475, height: 140), edge: .right, screen: macBook)
        #expect(abs(macFit.x - 1531) < 0.01)
        #expect(macFit.y == 39)
        #expect(macFit.width == 475)
        #expect(macFit.height == 140)
        #expect(macFit.maxX <= macBook.maxX + 0.01)
        #expect(macFit.minX >= macBook.minX)

        let short = SnapRect(x: 1920, y: 0, width: 1280, height: 900)
        let clamped = EdgeDock.fitted(SnapRect(x: 3186, y: 80, width: 240, height: 1621), edge: .right, screen: short)
        #expect(clamped.height == 900)
        #expect(clamped.minY >= short.minY)
        #expect(clamped.maxY <= short.maxY + 0.01)
    }

    @Test func aFourteenPointStripSlidesFullyOntoEachScreen() {
        let mini = SnapRect(x: 1920, y: 0, width: 1280, height: 800)
        let miniStrip = SnapRect(x: 3186, y: 120, width: 14, height: 480)
        let miniOpen = EdgeDock.onScreen(miniStrip, edge: .right, screen: mini)
        #expect(abs(miniOpen.maxX - mini.maxX) < 0.01)
        #expect(miniOpen.minX >= mini.minX)
        #expect(miniOpen.width >= 240)
        #expect(miniOpen.maxX <= mini.maxX)
        let miniBack = EdgeDock.strip(SnapRect(x: miniOpen.x, y: miniOpen.y, width: 440, height: miniOpen.height),
                                      edge: .right, screen: mini)
        #expect(abs(miniBack.minX - 3186) < 0.01)
        #expect(miniBack.width == EdgeDock.thickness)

        let studio = SnapRect(x: 0, y: 0, width: 1920, height: 1080)
        let studioStrip = SnapRect(x: 1906, y: 80, width: 14, height: 500)
        let studioOpen = EdgeDock.onScreen(studioStrip, edge: .right, screen: studio)
        #expect(abs(studioOpen.maxX - studio.maxX) < 0.01)
        #expect(studioOpen.minX >= 0)
        #expect(studioOpen.width >= 240)
        let wide = EdgeDock.onScreen(SnapRect(x: 1906, y: 80, width: 440, height: 640), edge: .right, screen: studio)
        #expect(abs(wide.minX - (1920 - 440)) < 0.01)
        #expect(wide.width == 440)
        #expect(wide.maxX <= studio.maxX)
    }
}

@Suite struct ProviderVisibilityTests {
    let google = ["antigravity", "gemini", "gemini-app", "google-ai-credits", "gemini-api", "vertex"]

    @Test func hidesOneFamilyMemberAndKeepsTheRest() {
        let hidden = ProviderVisibility.hiding("gemini-app", in: [])
        #expect(ProviderVisibility.visibleMembers(of: google, hidden: hidden)
                == ["antigravity", "gemini", "google-ai-credits", "gemini-api", "vertex"])
    }

    @Test func emptyGroupWhenEveryMemberIsHidden() {
        let hidden = Set(google)
        #expect(ProviderVisibility.visibleMembers(of: google, hidden: hidden).isEmpty)
    }

    @Test func showingIsReversible() {
        let hidden = ProviderVisibility.hiding("ollama", in: ["codex"])
        #expect(hidden == ["codex", "ollama"])
        #expect(ProviderVisibility.showing("ollama", in: hidden) == ["codex"])
        #expect(ProviderVisibility.visible(ids: ["claude", "codex", "ollama"], hidden: hidden)
                == ["claude"])
    }
}

@Suite struct SparklineSeriesTests {
    @Test func weeklyLabels() {
        #expect(SparklineSeries.isWeekly(label: "7D", windowSeconds: nil))
        #expect(SparklineSeries.isWeekly(label: "7D EST", windowSeconds: nil))
        #expect(SparklineSeries.isWeekly(label: "WEEKLY", windowSeconds: nil))
        #expect(SparklineSeries.isWeekly(label: "5H", windowSeconds: 18_000) == false)
        #expect(SparklineSeries.isWeekly(label: "PRO", windowSeconds: 604_800))
    }

    @Test func singleSampleIsAFlatMidline() {
        #expect(SparklineSeries.normalize([42]) == [0.5])
        #expect(SparklineSeries.normalize([3, 3, 3]) == [0.5, 0.5, 0.5])
    }

    @Test func normalizesAndDownsamples() {
        let pts = SparklineSeries.normalize([0, 50, 100])
        #expect(pts.count == 3)
        #expect(abs(pts[0] - 0) < 1e-9)
        #expect(abs(pts[1] - 0.5) < 1e-9)
        #expect(abs(pts[2] - 1) < 1e-9)
        let long = SparklineSeries.downsample((0..<100).map(Double.init), cap: 10)
        #expect(long.count == 10)
        #expect(long.first == 0 && long.last == 99)
    }
}

@Suite struct DockMotionTests {
    private let display = SnapRect(x: 0, y: 0, width: 3200, height: 1800)

    @Test func aStripOpensWhenThePointerIsOnItAndThePanelClampsInsideTheScreen() {
        let home = SnapRect(x: 2870, y: 80, width: 330, height: 500)
        #expect(Collapse.dockEdge(of: home, on: display) == .right)
        let strip = EdgeDock.strip(home, edge: .right, screen: display)
        #expect(strip.width == 14)
        #expect(strip.maxX == display.maxX)
        #expect(EdgeDock.wantsOpen(pointerX: strip.midX, pointerY: strip.midY,
                                   strip: strip, edge: .right, screen: display, home: home))
        #expect(EdgeDock.wantsOpen(pointerX: display.maxX - 1, pointerY: strip.midY,
                                   strip: strip, edge: .right, screen: display, home: home))
        #expect(EdgeDock.wantsOpen(pointerX: strip.minX - 40, pointerY: strip.midY,
                                   strip: strip, edge: .right, screen: display, home: home) == false)
        let opened = EdgeDock.fitted(home, edge: .right, screen: display)
        #expect(opened.width == 330)
        #expect(opened.maxX <= display.maxX)
        #expect(opened.minX >= display.minX)
    }

    @Test func movingATuckedPanelOffTheEdgeKeepsTheNewWidth() {
        let moved = SnapRect(x: 1920, y: 80, width: 330, height: 500)
        #expect(EdgeDock.contentWidthAfterMove(frame: moved, display: display, visible: display) == 330)
        let strip = SnapRect(x: display.maxX - 14, y: 80, width: 14, height: 500)
        #expect(EdgeDock.contentWidthAfterMove(frame: strip, display: display, visible: display) == nil)
    }
}
