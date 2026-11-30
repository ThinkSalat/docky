//
//  DockChromeMetricsService.swift
//  Docky
//
//  Live, magnification-aware totals used to size the dock chrome.
//  `TileContainerView` writes these as a byproduct of the walk it already
//  does for the anchor offset; `MainWindowView` reads them. Kept on its
//  own service so the writer (tile view) is NOT an observer — otherwise
//  every write would re-render the tile view it just measured.
//

import Combine
import CoreGraphics
import Foundation

struct DockChromeAxisGrowth: Equatable {
    var primary: CGFloat = 0
    var handoff: CGFloat = 0
}

final class DockChromeMetricsService: ObservableObject {
    static let shared = DockChromeMetricsService()

    /// Along-axis growth is tracked per visual surface. A single aggregate
    /// would make one capsule expand when the pointer magnifies a tile in
    /// the other capsule, visually bridging the detached Handoff dock.
    @Published private(set) var axisGrowth =
        DockChromeAxisGrowth()

    /// How far the chrome's center moves along the axis so it keeps
    /// covering a tile stack that is shifted to pin the icon under the
    /// cursor. Zero for a centered stack, which grows evenly both ways.
    @Published private(set) var alongAxisOffset: CGFloat = 0

    private init() {}

    func setAxisGrowth(
        primary: CGFloat,
        handoff: CGFloat,
        offset: CGFloat = 0
    ) {
        let next = DockChromeAxisGrowth(
            primary: primary,
            handoff: handoff
        )
        if abs(axisGrowth.primary - next.primary) > 0.0001
            || abs(axisGrowth.handoff - next.handoff) > 0.0001 {
            axisGrowth = next
        }
        if abs(alongAxisOffset - offset) > 0.0001 {
            alongAxisOffset = offset
        }
    }
}
