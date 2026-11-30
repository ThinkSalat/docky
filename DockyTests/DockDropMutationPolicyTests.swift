import CoreGraphics
import Foundation
import XCTest

final class DockDropMutationPolicyTests: XCTestCase {
    private struct Item: Equatable {
        let id: String
        let payload: String
    }

    func testMovingThroughAnAppRestartsFolderDwell() {
        let anchor = CGPoint(x: 300, y: 50)
        XCTAssertTrue(DockAppFolderHoverPolicy.pointerIsSettled(from: anchor, at: anchor))
        XCTAssertTrue(DockAppFolderHoverPolicy.pointerIsSettled(
            from: anchor, at: CGPoint(x: 302, y: 51)
        ))
        XCTAssertFalse(DockAppFolderHoverPolicy.pointerIsSettled(
            from: anchor, at: CGPoint(x: 305, y: 50)
        ))
    }

    func testScreenAnchorContinuesAcrossSectionAndWindowMovement() {
        // Pickup began at (900, 50); SwiftUI first recognized it 8 points left.
        let anchor = DockDragPointerAnchor(
            screenLocation: CGPoint(x: 892, y: 50),
            translation: CGSize(width: -8, height: 0)
        )
        // Reparenting the source and resizing the dock cannot change this origin.
        XCTAssertEqual(anchor.translation(at: CGPoint(x: 700, y: 65)),
                       CGSize(width: -200, height: -15))
        XCTAssertEqual(anchor.translation(at: CGPoint(x: 500, y: 40)),
                       CGSize(width: -400, height: 10))
        XCTAssertEqual(anchor.translation(at: CGPoint(x: 900, y: 50)), .zero)
    }

    func testUpwardPickupKeepsCorrectScreenOrigin() {
        let anchor = DockDragPointerAnchor(
            screenLocation: CGPoint(x: 900, y: 58),
            translation: CGSize(width: 0, height: -8)
        )
        XCTAssertEqual(anchor.translation(at: CGPoint(x: 850, y: 100)),
                       CGSize(width: -50, height: -50))
    }

    func testRunningAppInsertionPreviewShufflesNeighborsBeforeCommit() {
        let app = Item(id: "running:com.example.app", payload: "app")
        let pinned = [Item(id: "a", payload: "A"), Item(id: "b", payload: "B")]
        let canPin = DockRunningAppPinPolicy.bundleIdentifier(
            tileID: app.id, bundleIdentifier: "com.example.app"
        ) != nil
        for (index, expected) in [(0, [app.id, "a", "b"]),
                                  (1, ["a", app.id, "b"]),
                                  (2, ["a", "b", app.id])] {
            let preview = DockDropMutationPolicy.insertingPinnedPreview(
                into: pinned, draggedItem: app, destinationIndex: index,
                canBecomePinned: canPin, id: { $0.id }
            )
            XCTAssertEqual(preview.map(\.id), expected)
            XCTAssertEqual(preview.count, pinned.count + 1)
            XCTAssertEqual(Set(preview.map(\.id)).count, preview.count)
        }
    }

    func testPinnedPreviewMovesExistingSourceWithoutDuplicatingIt() {
        let source = Item(id: "a", payload: "A")
        let preview = DockDropMutationPolicy.insertingPinnedPreview(
            into: [source, Item(id: "b", payload: "B")],
            draggedItem: source, destinationIndex: 1,
            canBecomePinned: true, id: { $0.id }
        )
        XCTAssertEqual(preview.map(\.id), ["b", "a"])
    }

    func testDerivedAppTilesCannotBecomeStandalonePinPreviews() {
        for tileID in ["handoff:system-dock", "folder-running:folder:com.example.app"] {
            let canPin = DockRunningAppPinPolicy.bundleIdentifier(
                tileID: tileID, bundleIdentifier: "com.example.app"
            ) != nil
            let pinned = [Item(id: "a", payload: "A")]
            XCTAssertEqual(DockDropMutationPolicy.insertingPinnedPreview(
                into: pinned, draggedItem: Item(id: tileID, payload: "derived"),
                destinationIndex: 0, canBecomePinned: canPin, id: { $0.id }
            ), pinned)
        }
        XCTAssertNil(DockRunningAppPinPolicy.bundleIdentifier(
            tileID: "running:com.apple.finder", bundleIdentifier: "com.apple.finder"
        ))
    }

    func testAppFolderHoverDefaultsToTwoHundredMilliseconds() {
        XCTAssertEqual(
            DockAppFolderHoverPolicy.defaultDelay,
            0.2,
            accuracy: 0.000_1
        )
    }

    func testAppFolderHoverDelayStaysWithinConfigurableRange() {
        XCTAssertEqual(
            DockAppFolderHoverPolicy.normalizedDelay(-1),
            0
        )
        XCTAssertEqual(
            DockAppFolderHoverPolicy.normalizedDelay(0.35),
            0.35
        )
        XCTAssertEqual(
            DockAppFolderHoverPolicy.normalizedDelay(9),
            2
        )
    }

    func testAppFolderTargetRequiresCentralAcquisitionRegion() {
        let frame = CGRect(x: 100, y: 20, width: 80, height: 80)

        XCTAssertFalse(
            DockAppFolderTargetGeometryPolicy.shouldAcquire(
                location: CGPoint(x: 102, y: 60),
                frame: frame
            )
        )
        XCTAssertTrue(
            DockAppFolderTargetGeometryPolicy.shouldAcquire(
                location: CGPoint(x: 140, y: 60),
                frame: frame
            )
        )
    }

    func testAppFolderTargetRetainsPointerOutsideAcquisitionRegion() {
        let frame = CGRect(x: 100, y: 20, width: 80, height: 80)

        XCTAssertTrue(
            DockAppFolderTargetGeometryPolicy.shouldRetain(
                location: CGPoint(x: 102, y: 60),
                acquisitionFrame: frame,
                currentFrame: frame
            )
        )
    }

    func testAppFolderTargetRetainsAcrossPreviewLayoutShift() {
        let acquisitionFrame =
            CGRect(x: 100, y: 20, width: 80, height: 80)
        let shiftedFrame =
            CGRect(x: 180, y: 20, width: 80, height: 80)

        XCTAssertTrue(
            DockAppFolderTargetGeometryPolicy.shouldRetain(
                location: CGPoint(x: 140, y: 60),
                acquisitionFrame: acquisitionFrame,
                currentFrame: shiftedFrame
            )
        )
        XCTAssertFalse(
            DockAppFolderTargetGeometryPolicy.shouldRetain(
                location: CGPoint(x: 90, y: 60),
                acquisitionFrame: acquisitionFrame,
                currentFrame: shiftedFrame
            )
        )
    }

    func testRequestedVisibleOrderPreservesInvisibleAuthoritativeSlots() {
        let authoritative = [
            Item(id: "a", payload: "A"),
            Item(id: "hidden-1", payload: "H1"),
            Item(id: "b", payload: "B"),
            Item(id: "hidden-2", payload: "H2"),
            Item(id: "c", payload: "C"),
        ]

        let reordered = DockDropMutationPolicy.reorderingVisibleSubset(
            authoritative: authoritative,
            requestedVisibleIDs: ["c", "a", "b"],
            id: \.id
        )

        XCTAssertEqual(
            reordered,
            [
                Item(id: "c", payload: "C"),
                Item(id: "hidden-1", payload: "H1"),
                Item(id: "a", payload: "A"),
                Item(id: "hidden-2", payload: "H2"),
                Item(id: "b", payload: "B"),
            ]
        )
    }

    func testRequestedVisibleOrderPreservesOriginalItemValues() {
        let authoritative = [
            Item(id: "first", payload: "original-first"),
            Item(id: "second", payload: "original-second"),
        ]

        let reordered = DockDropMutationPolicy.reorderingVisibleSubset(
            authoritative: authoritative,
            requestedVisibleIDs: ["second", "first"],
            id: \.id
        )

        XCTAssertEqual(
            reordered,
            [
                Item(id: "second", payload: "original-second"),
                Item(id: "first", payload: "original-first"),
            ]
        )
    }

    func testEmptyRequestedSubsetIsIdentity() {
        let authoritative = [
            Item(id: "a", payload: "A"),
            Item(id: "b", payload: "B"),
        ]

        let reordered = DockDropMutationPolicy.reorderingVisibleSubset(
            authoritative: authoritative,
            requestedVisibleIDs: [],
            id: \.id
        )

        XCTAssertEqual(reordered, authoritative)
    }

    func testRequestedVisibleOrderRejectsUnknownID() {
        XCTAssertNil(
            DockDropMutationPolicy.reorderingVisibleSubset(
                authoritative: ["a", "b"],
                requestedVisibleIDs: ["a", "missing"],
                id: { $0 }
            )
        )
    }

    func testRequestedVisibleOrderRejectsDuplicateRequestedID() {
        XCTAssertNil(
            DockDropMutationPolicy.reorderingVisibleSubset(
                authoritative: ["a", "b"],
                requestedVisibleIDs: ["a", "a"],
                id: { $0 }
            )
        )
    }

    func testRequestedVisibleOrderRejectsDuplicateAuthoritativeID() {
        XCTAssertNil(
            DockDropMutationPolicy.reorderingVisibleSubset(
                authoritative: ["a", "a"],
                requestedVisibleIDs: ["a"],
                id: { $0 }
            )
        )
    }

    func testSourceDestinationMoveUsesVisibleListAfterSourceRemoval() {
        let reordered = DockDropMutationPolicy.reorderingVisibleSubset(
            authoritativeIDs: ["a", "hidden", "b", "c"],
            visibleIDs: ["a", "b", "c"],
            sourceID: "a",
            destinationIndex: 2
        )

        XCTAssertEqual(reordered, ["b", "hidden", "c", "a"])
    }

    func testSourceDestinationMoveClampsBeforeLeadingEdge() {
        let reordered = DockDropMutationPolicy.reorderingVisibleSubset(
            authoritativeIDs: ["a", "b", "c"],
            visibleIDs: ["a", "b", "c"],
            sourceID: "c",
            destinationIndex: -100
        )

        XCTAssertEqual(reordered, ["c", "a", "b"])
    }

    func testSourceDestinationMoveClampsAfterTrailingEdge() {
        let reordered = DockDropMutationPolicy.reorderingVisibleSubset(
            authoritativeIDs: ["a", "b", "c"],
            visibleIDs: ["a", "b", "c"],
            sourceID: "a",
            destinationIndex: 100
        )

        XCTAssertEqual(reordered, ["b", "c", "a"])
    }

    func testSourceDestinationMoveRejectsMissingSource() {
        XCTAssertNil(
            DockDropMutationPolicy.reorderingVisibleSubset(
                authoritativeIDs: ["a", "b"],
                visibleIDs: ["a", "b"],
                sourceID: "missing",
                destinationIndex: 0
            )
        )
    }

    func testVisibleInsertionPreservesInvisibleItemsAroundAnchor() {
        let authoritative = ["hidden-leading", "a", "hidden-middle", "b", "hidden-tail"]

        XCTAssertEqual(
            DockDropMutationPolicy.authoritativeInsertionIndex(
                authoritative: authoritative,
                visibleIDs: ["a", "b"],
                visibleDestinationIndex: 0,
                id: { $0 }
            ),
            1
        )
        XCTAssertEqual(
            DockDropMutationPolicy.authoritativeInsertionIndex(
                authoritative: authoritative,
                visibleIDs: ["a", "b"],
                visibleDestinationIndex: 1,
                id: { $0 }
            ),
            3
        )
        XCTAssertEqual(
            DockDropMutationPolicy.authoritativeInsertionIndex(
                authoritative: authoritative,
                visibleIDs: ["a", "b"],
                visibleDestinationIndex: 2,
                id: { $0 }
            ),
            4
        )
    }

    func testVisibleInsertionBoundarySurvivesFolderCollapseTransformation() {
        struct LayoutItem: Equatable {
            let id: String
            let members: [String]
        }

        let authoritative = [
            LayoutItem(id: "hidden", members: []),
            LayoutItem(id: "folder", members: ["source", "other"]),
        ]

        let insertionIndex =
            DockDropMutationPolicy
            .authoritativeInsertionIndexAfterTransformingPrefix(
                authoritative: authoritative,
                visibleIDs: ["folder"],
                visibleDestinationIndex: 1,
                id: \.id,
                transformPrefix: { prefix in
                    prefix.map { item in
                        guard item.id == "folder" else {
                            return item
                        }
                        return LayoutItem(
                            id: "other",
                            members: ["other"]
                        )
                    }
                }
            )

        XCTAssertEqual(insertionIndex, 2)
    }

    func testVisibleInsertionAppendsWhenNoTargetItemsMaterialize() {
        XCTAssertEqual(
            DockDropMutationPolicy.authoritativeInsertionIndex(
                authoritative: ["hidden-a", "hidden-b"],
                visibleIDs: [],
                visibleDestinationIndex: 0,
                id: { $0 }
            ),
            2
        )
    }

    func testVisibleInsertionRejectsUnknownOrDuplicateIDs() {
        XCTAssertNil(
            DockDropMutationPolicy.authoritativeInsertionIndex(
                authoritative: ["a", "b"],
                visibleIDs: ["a", "missing"],
                visibleDestinationIndex: 1,
                id: { $0 }
            )
        )
        XCTAssertNil(
            DockDropMutationPolicy.authoritativeInsertionIndex(
                authoritative: ["a", "a"],
                visibleIDs: ["a"],
                visibleDestinationIndex: 1,
                id: { $0 }
            )
        )
        XCTAssertNil(
            DockDropMutationPolicy.authoritativeInsertionIndex(
                authoritative: ["a", "b"],
                visibleIDs: ["a", "a"],
                visibleDestinationIndex: 1,
                id: { $0 }
            )
        )
    }

    func testUnpinnedAppOverRunningStripAppendsToPinned() {
        let destination = DockDropAxisRegionPolicy.destination(
            for: .unpinnedApp,
            over: .running,
            canDropIntoPinned: true,
            canDropIntoTrailing: false,
            authoritativePinnedCount: 3,
            authoritativeTrailingCount: 2
        )

        XCTAssertEqual(destination, .pinned(index: 3))
    }

    func testUnpinnedAppOverRunningStripSupportsEmptyPinnedLayout() {
        let destination = DockDropAxisRegionPolicy.destination(
            for: .unpinnedApp,
            over: .running,
            canDropIntoPinned: true,
            canDropIntoTrailing: false,
            authoritativePinnedCount: 0,
            authoritativeTrailingCount: 1
        )

        XCTAssertEqual(destination, .pinned(index: 0))
    }

    func testRunningStripDoesNotMoveAlreadyPinnedSource() {
        XCTAssertNil(
            DockDropAxisRegionPolicy.destination(
                for: .pinned,
                over: .running,
                canDropIntoPinned: true,
                canDropIntoTrailing: false,
                authoritativePinnedCount: 3,
                authoritativeTrailingCount: 1
            )
        )
    }

    func testRunningStripRequiresPinnedCapability() {
        XCTAssertNil(
            DockDropAxisRegionPolicy.destination(
                for: .unpinnedApp,
                over: .running,
                canDropIntoPinned: false,
                canDropIntoTrailing: false,
                authoritativePinnedCount: 3,
                authoritativeTrailingCount: 1
            )
        )
    }

    func testPinnedAndTrailingDestinationsClampToAuthoritativeBounds() {
        XCTAssertEqual(
            DockDropAxisRegionPolicy.destination(
                for: .trailing,
                over: .pinned(insertionIndex: 99),
                canDropIntoPinned: true,
                canDropIntoTrailing: true,
                authoritativePinnedCount: 4,
                authoritativeTrailingCount: 2
            ),
            .pinned(index: 4)
        )
        XCTAssertEqual(
            DockDropAxisRegionPolicy.destination(
                for: .pinned,
                over: .trailing(insertionIndex: -5),
                canDropIntoPinned: true,
                canDropIntoTrailing: true,
                authoritativePinnedCount: 4,
                authoritativeTrailingCount: 2
            ),
            .trailing(index: 0)
        )
    }

    func testAxisRegionRequiresMatchingDestinationCapability() {
        XCTAssertNil(
            DockDropAxisRegionPolicy.destination(
                for: .unpinnedApp,
                over: .pinned(insertionIndex: 1),
                canDropIntoPinned: false,
                canDropIntoTrailing: true,
                authoritativePinnedCount: 3,
                authoritativeTrailingCount: 2
            )
        )
        XCTAssertNil(
            DockDropAxisRegionPolicy.destination(
                for: .unpinnedApp,
                over: .trailing(insertionIndex: 1),
                canDropIntoPinned: true,
                canDropIntoTrailing: false,
                authoritativePinnedCount: 3,
                authoritativeTrailingCount: 2
            )
        )
    }

    func testPinnedAppGroupingUsesTargetFirstAndReplacementAnchor() {
        let plan = DockAppGroupLayoutPolicy.plan(
            sourceBundleIdentifiers: [
                "net.whatsapp.WhatsApp",
                "com.spotify.client",
                "net.whatsapp.WhatsApp",
            ],
            target: .pinnedApp(
                itemID: "app:com.spotify.client",
                bundleIdentifier: "com.spotify.client"
            )
        )

        XCTAssertEqual(
            plan,
            DockAppGroupLayoutPlan(
                bundleIdentifiersToDetach: [
                    "net.whatsapp.WhatsApp",
                ],
                folderBundleIdentifiers: [
                    "com.spotify.client",
                    "net.whatsapp.WhatsApp",
                ],
                placement: .replacingPinnedItem(
                    itemID: "app:com.spotify.client"
                )
            )
        )
    }

    func testPinnedFolderGroupingPreservesMembersThenPickupOrder() {
        let plan = DockAppGroupLayoutPolicy.plan(
            sourceBundleIdentifiers: [
                "com.apple.Music",
                "com.spotify.client",
                "net.whatsapp.WhatsApp",
                "com.apple.Music",
            ],
            target: .pinnedFolder(
                itemID: "custom:media",
                bundleIdentifiers: [
                    "com.spotify.client",
                    "com.apple.podcasts",
                ]
            )
        )

        XCTAssertEqual(
            plan,
            DockAppGroupLayoutPlan(
                bundleIdentifiersToDetach: [
                    "com.apple.Music",
                    "net.whatsapp.WhatsApp",
                ],
                folderBundleIdentifiers: [
                    "com.spotify.client",
                    "com.apple.podcasts",
                    "com.apple.Music",
                    "net.whatsapp.WhatsApp",
                ],
                placement: .updatingPinnedFolder(
                    itemID: "custom:media"
                )
            )
        )
    }

    func testRunningAppGroupingCreatesAppendPinnedPlan() {
        let plan = DockAppGroupLayoutPolicy.plan(
            sourceBundleIdentifiers: [
                "net.whatsapp.WhatsApp",
            ],
            target: .runningApp(
                bundleIdentifier: "com.spotify.client"
            )
        )

        XCTAssertEqual(
            plan,
            DockAppGroupLayoutPlan(
                bundleIdentifiersToDetach: [
                    "com.spotify.client",
                    "net.whatsapp.WhatsApp",
                ],
                folderBundleIdentifiers: [
                    "com.spotify.client",
                    "net.whatsapp.WhatsApp",
                ],
                placement: .appendPinned
            )
        )
    }

    func testRunningAppGroupingDeduplicatesTargetFromSources() {
        let plan = DockAppGroupLayoutPolicy.plan(
            sourceBundleIdentifiers: [
                "com.spotify.client",
                "net.whatsapp.WhatsApp",
                "net.whatsapp.WhatsApp",
            ],
            target: .runningApp(
                bundleIdentifier: "com.spotify.client"
            )
        )

        XCTAssertEqual(
            plan?.folderBundleIdentifiers,
            [
                "com.spotify.client",
                "net.whatsapp.WhatsApp",
            ]
        )
    }

    func testGroupingFiltersEmptyAndFinderSourcesWithoutChangingOrder() {
        let plan = DockAppGroupLayoutPolicy.plan(
            sourceBundleIdentifiers: [
                "",
                "com.apple.finder",
                "net.whatsapp.WhatsApp",
                "com.apple.Music",
            ],
            target: .pinnedApp(
                itemID: "app:com.spotify.client",
                bundleIdentifier: "com.spotify.client"
            )
        )

        XCTAssertEqual(
            plan?.folderBundleIdentifiers,
            [
                "com.spotify.client",
                "net.whatsapp.WhatsApp",
                "com.apple.Music",
            ]
        )
    }

    func testGroupingRejectsTargetOnlyNoOp() {
        XCTAssertNil(
            DockAppGroupLayoutPolicy.plan(
                sourceBundleIdentifiers: [
                    "com.spotify.client",
                    "com.spotify.client",
                ],
                target: .runningApp(
                    bundleIdentifier: "com.spotify.client"
                )
            )
        )
    }

    func testGroupingRejectsFinderTarget() {
        XCTAssertNil(
            DockAppGroupLayoutPolicy.plan(
                sourceBundleIdentifiers: [
                    "net.whatsapp.WhatsApp",
                ],
                target: .runningApp(
                    bundleIdentifier: "com.apple.finder"
                )
            )
        )
    }

    func testGroupingRejectsCorruptExistingFolderMembership() {
        XCTAssertNil(
            DockAppGroupLayoutPolicy.plan(
                sourceBundleIdentifiers: [
                    "net.whatsapp.WhatsApp",
                ],
                target: .pinnedFolder(
                    itemID: "custom:media",
                    bundleIdentifiers: [
                        "com.spotify.client",
                        "com.spotify.client",
                    ]
                )
            )
        )
    }
}
