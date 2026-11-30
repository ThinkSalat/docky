import CoreGraphics
import Foundation

/// Stateless 1D magnification math. Lives outside the service so callers can
/// plug in their own base/max/radius for a given layout pass without
/// threading those through publishers.
struct DockMagnificationModel {
    /// Resting tile extent along the dock axis.
    var baseSize: CGFloat
    /// Peak tile extent at the cursor.
    var maxSize: CGFloat
    /// Radius (along the dock axis) over which the falloff is non-zero.
    /// Typically ~2.5 × baseSize.
    var influenceRadius: CGFloat
    /// Global 0…1 ramp from `DockMagnificationService`.
    var strength: CGFloat
    /// Cursor position along the dock axis, in the same coordinate space as
    /// `restAxisCenter`. Nil disables magnification.
    var cursorAxisLocation: CGFloat?

    /// Magnified along-axis extent for a tile whose rest center is at
    /// `restAxisCenter`. Falls back to `restSize` when magnification is off.
    func magnifiedExtent(restSize: CGFloat, restAxisCenter: CGFloat) -> CGFloat {
        guard strength > 0,
              maxSize > restSize,
              let cursor = cursorAxisLocation,
              influenceRadius > 0 else {
            return restSize
        }
        let distance = abs(cursor - restAxisCenter)
        let t = min(1, distance / influenceRadius)
        let falloff = 0.5 * (1 + cos(.pi * t)) * strength
        return restSize + (maxSize - restSize) * falloff
    }
}

/// Magnified layout of the whole dock for one cursor position, resolved in
/// a single walk over the tiles. Stateless like `DockMagnificationModel`,
/// so a view computes it once per update and looks each tile up by id.
struct DockMagnificationLayout {
    struct Item {
        let id: String
        /// Resting extent along the dock axis.
        let restExtent: CGFloat
        /// Whether the tile takes part in magnification.
        let magnifies: Bool
        /// An explicit gap between detached surfaces; nil uses normal tile spacing.
        var gapBefore: CGFloat? = nil
    }

    /// Magnified icon side per tile id. Tiles that are missing render at
    /// their resting size.
    let iconSizes: [String: CGFloat]
    /// Sum of (magnified − rest) extent over every tile along the dock
    /// axis. Strength is already baked in via the per-tile sizes.
    let totalGrowth: CGFloat
    /// Magnified axis position corresponding to the cursor's resting
    /// position, used by the anchor offset to keep the under-cursor icon
    /// pinned to the cursor.
    let anchoredMag: CGFloat

    /// - Parameters:
    ///   - restIconSize: Resting icon side, the size magnification grows from.
    ///   - cursor: Cursor position along the dock axis, in the same
    ///     leading-relative space the items are laid out in.
    ///   - magnifiedExtent: Along-axis extent of the item at the given index
    ///     once its icon side is magnified to the given size.
    init(
        items: [Item],
        spacing: CGFloat,
        edgePadding: CGFloat,
        restIconSize: CGFloat,
        model: DockMagnificationModel,
        cursor: CGFloat,
        magnifiedExtent: (Int, CGFloat) -> CGFloat
    ) {
        // Rest centers: spacings are uniform across sections and dividers,
        // so a single cumulative pass matches the rendered layout.
        var iconSizes: [String: CGFloat] = [:]
        iconSizes.reserveCapacity(items.count)
        var runningOffset = edgePadding
        for (index, item) in items.enumerated() {
            if iconSizes[item.id] == nil {
                iconSizes[item.id] = item.magnifies
                    ? model.magnifiedExtent(
                        restSize: restIconSize,
                        restAxisCenter: runningOffset + item.restExtent / 2
                    )
                    : restIconSize
            }
            runningOffset += item.restExtent
            if index < items.count - 1 {
                runningOffset += items[index + 1].gapBefore ?? spacing
            }
        }

        var restCursor = edgePadding
        var magCursor = edgePadding
        var totalGrowth: CGFloat = 0
        var anchoredMag: CGFloat? = nil

        if cursor < edgePadding {
            anchoredMag = cursor
        }

        for (index, item) in items.enumerated() {
            if index > 0 {
                let gap = item.gapBefore ?? spacing
                let restGapStart = restCursor
                restCursor += gap
                magCursor += gap
                if anchoredMag == nil, cursor < restCursor {
                    let denom = gap > 0 ? gap : 1
                    let fraction = (cursor - restGapStart) / denom
                    anchoredMag = magCursor - gap + fraction * gap
                }
            }

            let iconSize = iconSizes[item.id] ?? restIconSize
            let magSize = iconSize > restIconSize
                ? magnifiedExtent(index, iconSize)
                : item.restExtent

            let restTileStart = restCursor
            let magTileStart = magCursor
            restCursor += item.restExtent
            magCursor += magSize

            if anchoredMag == nil, cursor < restCursor {
                let denom = item.restExtent > 0 ? item.restExtent : 1
                let fraction = (cursor - restTileStart) / denom
                anchoredMag = magTileStart + fraction * magSize
            }

            totalGrowth += magSize - item.restExtent
        }

        self.iconSizes = iconSizes
        self.totalGrowth = totalGrowth
        self.anchoredMag = anchoredMag ?? (cursor + totalGrowth)
    }
}
