import Foundation
import XCTest

final class DockResponsivenessTests: XCTestCase {
    @MainActor
    func testSlowApplicationScanDoesNotBlockMainActor() async {
        let scanStarted = expectation(description: "background scan started")
        let mainActorResponded = expectation(description: "main actor stayed responsive")
        let releaseScan = DispatchSemaphore(value: 0)
        let worker = RunningApplicationSnapshotWorker { excluded in
            XCTAssertFalse(Thread.isMainThread)
            XCTAssertEqual(excluded, "gt.quintero.Docky")
            scanStarted.fulfill()
            XCTAssertEqual(releaseScan.wait(timeout: .now() + 3), .success)
            return [:]
        }
        let scan = Task { await worker.snapshot(excluding: "gt.quintero.Docky") }
        await fulfillment(of: [scanStarted], timeout: 2)
        Task { @MainActor in mainActorResponded.fulfill() }
        await fulfillment(of: [mainActorResponded], timeout: 1)
        releaseScan.signal()
        let result = await scan.value
        XCTAssertTrue(result.isEmpty)
    }

    func testDetachedSurfaceGapUsesActualRestCenters() {
        let items = [
            DockMagnificationLayout.Item(id: "primary", restExtent: 40, magnifies: true),
            DockMagnificationLayout.Item(id: "handoff", restExtent: 40, magnifies: true, gapBefore: 100),
        ]
        let model = DockMagnificationModel(
            baseSize: 40, maxSize: 80, influenceRadius: 50,
            strength: 1, cursorAxisLocation: 170
        )
        let layout = DockMagnificationLayout(
            items: items, spacing: 8, edgePadding: 10,
            restIconSize: 40, model: model, cursor: 170,
            magnifiedExtent: { _, size in size }
        )
        XCTAssertEqual(layout.iconSizes["primary"], 40)
        XCTAssertEqual(layout.iconSizes["handoff"], 80)
        XCTAssertEqual(layout.totalGrowth, 40)
        XCTAssertEqual(layout.anchoredMag, 190)
    }

    func testPointerInsideDetachedGapDoesNotJumpAcrossIt() {
        let model = DockMagnificationModel(
            baseSize: 40, maxSize: 80, influenceRadius: 50,
            strength: 0, cursorAxisLocation: 100
        )
        let layout = DockMagnificationLayout(
            items: [
                .init(id: "primary", restExtent: 40, magnifies: true),
                .init(id: "handoff", restExtent: 40, magnifies: true, gapBefore: 100),
            ],
            spacing: 8, edgePadding: 10, restIconSize: 40,
            model: model, cursor: 100, magnifiedExtent: { _, size in size }
        )
        XCTAssertEqual(layout.anchoredMag, 100)
        XCTAssertEqual(layout.totalGrowth, 0)
    }
}
