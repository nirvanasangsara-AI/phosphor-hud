import Foundation
import Testing
@testable import PhosphorCore

@Suite struct CollapseTests {
    @Test func newInstallIsDoubleClickAndExpanded() {
        let state = CollapseState.restored(mode: nil, remembered: nil, expanded: nil)
        #expect(state == .fresh)
        #expect(state.mode == .doubleClick)
        #expect(state.expanded)
        #expect(!state.pinned)
        #expect(Collapse.hoverLeaveDelay == 0.8)
    }

    @Test func unknownSavedModeFallsBackToDoubleClick() {
        let state = CollapseState.restored(mode: "hover", remembered: "pin", expanded: false)
        #expect(state.mode == .doubleClick)
        #expect(state.remembered == .doubleClick)
        #expect(!state.expanded)
    }

    @Test func pinAndAutoRestoreToTheirRestingFrames() {
        let pin = CollapseState.restored(mode: "pin", remembered: "auto", expanded: false)
        #expect(pin.mode == .pin)
        #expect(pin.remembered == .auto)
        #expect(pin.expanded)

        let auto = CollapseState.restored(mode: "auto", remembered: "doubleClick", expanded: true)
        #expect(auto.mode == .auto)
        #expect(auto.remembered == .auto)
        #expect(!auto.expanded)
        #expect(!auto.held)
        #expect(!auto.armed)
    }

    @Test func doubleClickTogglesOnlyInThatMode() {
        var state = CollapseState.fresh
        state = Collapse.reduce(state, .doubleClick)
        #expect(!state.expanded)
        state = Collapse.reduce(state, .doubleClick)
        #expect(state.expanded)

        let pinned = Collapse.reduce(state, .choose(.pin))
        #expect(Collapse.reduce(pinned, .doubleClick) == pinned)
        let auto = Collapse.reduce(.fresh, .choose(.auto))
        #expect(Collapse.reduce(auto, .doubleClick) == auto)
    }

    @Test func pinIgnoresHoverClickAndStaysOpen() {
        let pinned = Collapse.reduce(.fresh, .togglePin)
        #expect(pinned.pinned)
        #expect(pinned.expanded)
        #expect(pinned.remembered == .doubleClick)
        var state = pinned
        for event in [CollapseEvent.pointerEntered, .pointerExited, .delayElapsed, .clickStrip, .doubleClick] {
            state = Collapse.reduce(state, event)
        }
        #expect(state == pinned)
    }

    @Test func headerPinRestoresThePreviousMode() {
        var state = Collapse.reduce(.fresh, .choose(.auto))
        #expect(!state.expanded)
        state = Collapse.reduce(state, .togglePin)
        #expect(state.mode == .pin)
        #expect(state.remembered == .auto)
        #expect(state.expanded)
        state = Collapse.reduce(state, .togglePin)
        #expect(state.mode == .auto)
        #expect(!state.expanded)

        state = Collapse.reduce(.fresh, .togglePin)
        state = Collapse.reduce(state, .togglePin)
        #expect(state.mode == .doubleClick)
        #expect(state.expanded)
    }

    @Test func choosingAModeFromTheMenu() {
        var state = CollapseState.fresh
        state = Collapse.reduce(state, .doubleClick)
        #expect(!state.expanded)
        state = Collapse.reduce(state, .choose(.doubleClick))
        #expect(state.mode == .doubleClick)
        #expect(!state.expanded)

        state = Collapse.reduce(state, .choose(.auto))
        #expect(state.mode == .auto)
        #expect(state.remembered == .auto)
        #expect(!state.expanded)

        state = Collapse.reduce(state, .choose(.pin))
        #expect(state.pinned)
        #expect(state.remembered == .auto)
        #expect(state.expanded)

        state = Collapse.reduce(state, .choose(.doubleClick))
        #expect(state.mode == .doubleClick)
        #expect(state.remembered == .doubleClick)
        #expect(state.expanded)
    }

    @Test func doubleClickHoverOpensAndLeaveFolds() {
        var state = Collapse.reduce(.fresh, .doubleClick)
        #expect(!state.expanded)
        state = Collapse.reduce(state, .pointerEntered)
        #expect(state.expanded)
        #expect(state.hoverPeek)
        state = Collapse.reduce(state, .pointerExited)
        #expect(!state.expanded)
        #expect(!state.hoverPeek)
        state = Collapse.reduce(state, .doubleClick)
        #expect(state.expanded)
        #expect(Collapse.reduce(state, .pointerExited) == state)
    }

    @Test func autoHoverOpensAndFoldsAfterTheDelay() {
        var state = Collapse.reduce(.fresh, .choose(.auto))
        #expect(!state.expanded)
        state = Collapse.reduce(state, .pointerEntered)
        #expect(state.expanded)
        #expect(!state.armed)
        state = Collapse.reduce(state, .pointerExited)
        #expect(state.expanded)
        #expect(state.armed)
        let pending = state
        state = Collapse.reduce(state, .pointerEntered)
        #expect(state.expanded)
        #expect(!state.armed)
        #expect(Collapse.reduce(state, .delayElapsed) == state)
        state = Collapse.reduce(pending, .delayElapsed)
        #expect(!state.expanded)
        #expect(!state.armed)
    }

    @Test func clickHoldsAutoOpenUntilThePointerLeaves() {
        var state = Collapse.reduce(.fresh, .choose(.auto))
        state = Collapse.reduce(state, .pointerEntered)
        state = Collapse.reduce(state, .clickStrip)
        #expect(state.held)
        #expect(state.expanded)
        #expect(!state.armed)
        #expect(Collapse.reduce(state, .delayElapsed) == state)
        state = Collapse.reduce(state, .pointerExited)
        #expect(!state.expanded)
        #expect(!state.held)
        #expect(!state.armed)
    }

    @Test func clickOnAFoldedStripOpensAndTheNextHoverCycleFoldsAgain() {
        var state = Collapse.reduce(.fresh, .choose(.auto))
        state = Collapse.reduce(state, .clickStrip)
        #expect(state.expanded)
        #expect(!state.held)
        state = Collapse.reduce(state, .pointerExited)
        #expect(state.armed)
        state = Collapse.reduce(state, .delayElapsed)
        #expect(!state.expanded)
        #expect(!state.held)
        state = Collapse.reduce(state, .pointerEntered)
        state = Collapse.reduce(state, .clickStrip)
        #expect(state.held)
        state = Collapse.reduce(state, .pointerExited)
        #expect(!state.expanded)
        #expect(!state.held)
        state = Collapse.reduce(state, .pointerEntered)
        state = Collapse.reduce(state, .pointerExited)
        state = Collapse.reduce(state, .delayElapsed)
        #expect(!state.expanded)
        #expect(!state.held)
    }

    @Test func autoCollapseDocksAPanelOnTheEdgeAndFoldsOneInTheMiddle() {
        let screen = SnapRect(x: 0, y: 0, width: 1920, height: 1080)
        let flush = SnapRect(x: 1920 - 440, y: 200, width: 440, height: 600)
        #expect(Collapse.dockEdge(of: flush, on: screen) == .right)
        let near = SnapRect(x: 1920 - 440 - 6, y: 200, width: 440, height: 600)
        #expect(Collapse.dockEdge(of: near, on: screen) == .right)
        let away = SnapRect(x: 400, y: 200, width: 440, height: 600)
        #expect(Collapse.dockEdge(of: away, on: screen) == nil)
        #expect(Collapse.edgeBand == 8)
        let mini = SnapRect(x: 0, y: 0, width: 3200, height: 1800)
        let miniPanel = SnapRect(x: 2870, y: 80, width: 330, height: 600)
        let distances = EdgeDock.edgeDistances(miniPanel, on: mini)
        #expect(miniPanel.maxX == 3200)
        #expect(distances.right == 0)
        #expect(Collapse.dockEdge(of: miniPanel, on: mini) == .right)
        let display = SnapRect(x: 0, y: 0, width: 1440, height: 900)
        let visible = SnapRect(x: 0, y: 80, width: 1440, height: 780)
        let corner = SnapRect(x: 1440 - 330, y: 900 - 400, width: 330, height: 400)
        #expect(EdgeDock.attach(frame: corner, display: display, visible: visible, tolerance: 8)?.edge == .right)
        let underBar = SnapRect(x: 400, y: 660, width: 330, height: 200)
        #expect(EdgeDock.attach(frame: underBar, display: display, visible: visible, tolerance: 8)?.edge == .top)
        let behindBar = SnapRect(x: 400, y: 700, width: 330, height: 200)
        let top = EdgeDock.attach(frame: behindBar, display: display, visible: visible, tolerance: 8)
        #expect(top?.edge == .top)
        #expect(top?.screen.maxY == visible.maxY)
        let strip = EdgeDock.strip(behindBar, edge: .top, screen: top!.screen)
        #expect(strip.maxY == visible.maxY)
        #expect(strip.height == EdgeDock.thickness)
        #expect(EdgeDock.wantsOpen(pointerX: strip.midX, pointerY: visible.maxY - 1,
                                   strip: strip, edge: .top, screen: visible, home: behindBar))
        #expect(EdgeDock.edgeWhileDragging(saved: .top, moved: false) == .top)
        #expect(EdgeDock.edgeWhileDragging(saved: .top, moved: true) == nil)
        #expect(EdgeDock.leaveDwell > 0)
        #expect(EdgeDock.reopenHold > 0)
        #expect(EdgeDock.reopenHold < 0.2)
        let cornerScreen = SnapRect(x: 0, y: 0, width: 1440, height: 900)
        let cornerStrip = SnapRect(x: 0, y: 0, width: 14, height: 220)
        #expect(EdgeDock.hoverTarget(x: 20, y: 6, strip: cornerStrip, edge: .left, screen: cornerScreen, home: cornerStrip))
        #expect(EdgeDock.inCorner(x: 8, y: 4, edge: .left, screen: cornerScreen, strip: cornerStrip))
        #expect(!EdgeDock.hoverTarget(x: 80, y: 400, strip: cornerStrip, edge: .left, screen: cornerScreen, home: cornerStrip))
        #expect(EdgeDock.staysOpen(onPanel: true, onDetail: false))
        #expect(!EdgeDock.staysOpen(onPanel: false, onDetail: false))
        let home = SnapRect(x: 0, y: 0, width: 330, height: 400)
        let cornerWall = EdgeDock.onWall(x: 1, y: 1, edge: .left, screen: cornerScreen, span: home)
        #expect(cornerWall)
        #expect(!EdgeDock.staysOpen(onPanel: false, onDetail: false))
        let reopen = EdgeReopen.ready.leaving()
        let held = reopen.tick(wantsOpen: true)
        #expect(!held.mayOpen)
        let cleared = held.state.tick(wantsOpen: false)
        #expect(cleared.state.armed)
        #expect(!cleared.mayOpen)
        let back = cleared.state.tick(wantsOpen: true)
        #expect(back.mayOpen)
    }
}
