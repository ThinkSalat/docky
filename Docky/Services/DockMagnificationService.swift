//
//  DockMagnificationService.swift
//  Docky
//
//  Drives the live "scale icons under the cursor" effect. Pointer state is
//  pushed from a SwiftUI `.onContinuousHover` on the tile container; the
//  enter/exit ramp is interpolated here so neither the cursor stream nor
//  the magnification factor ever pop.
//

import AppKit
import Combine
import CoreGraphics
import Foundation
import Observation
import QuartzCore

@Observable
final class DockMagnificationService {
    static let shared = DockMagnificationService()

    /// Animated factor in [0, 1]. Multiplied into the per-icon falloff so the
    /// effect ramps in/out without a jarring snap when the cursor crosses
    /// the dock boundary.
    private(set) var strength: CGFloat = 0

    /// Pointer location in the tile container's local coordinate space, or
    /// nil when the pointer is outside the magnification region.
    private(set) var pointerLocation: CGPoint? = nil

    /// Whether `pointerLocation` is set. Observed separately so views that
    /// only care about the pointer being present are not invalidated by
    /// every pointer move.
    private(set) var isTrackingPointer = false

    /// Maps the cosine half-bell so that t=0 → 1 and t=1 → 0.
    /// Apple Dock's curve has been studied this way; not a perfect match
    /// but visually very close.
    private static let rampDuration: CFTimeInterval = 0.15

    @ObservationIgnored private var rampSource: CGFloat = 0
    @ObservationIgnored private var rampTarget: CGFloat = 0
    @ObservationIgnored private var rampStart: CFTimeInterval = 0
    @ObservationIgnored private var rampTimer: Timer?

    /// Newest pointer position that has not been published yet. Mouse
    /// events can arrive several times per display frame; publishing each
    /// one re-renders the dock for positions that never reach the screen.
    @ObservationIgnored private var pendingLocation: CGPoint?
    @ObservationIgnored private var lastPublishTime: CFTimeInterval = 0
    @ObservationIgnored private var publishTimer: Timer?
    @ObservationIgnored private var frameInterval = DockMagnificationService.fastestFrameInterval()
    @ObservationIgnored private var screenObserver: NSObjectProtocol?
    /// Called after the pointer location or ramp strength changes, so
    /// `TileMagnificationState` can resolve tile sizes without any view
    /// having to observe the pointer.
    @ObservationIgnored var onUpdate: (() -> Void)?

    private init() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.frameInterval = Self.fastestFrameInterval()
            }
        }
    }

    /// Frame duration of the fastest attached display, so publishing is
    /// never slower than any screen the dock can be on.
    private static func fastestFrameInterval() -> CFTimeInterval {
        let framesPerSecond = NSScreen.screens.map(\.maximumFramesPerSecond).max() ?? 60
        return 1.0 / CFTimeInterval(max(framesPerSecond, 60))
    }

    /// Pointer has entered the dock hit region and we now have a live axis
    /// coordinate to track. Called from `.onContinuousHover` with
    /// `.active(location)`.
    func updatePointer(at location: CGPoint) {
        // Sub-pixel pointer jitter would publish identical-looking values
        // and re-render the dock for nothing. Round-trip suppression keeps
        // mouseMoved spam from spiking CPU.
        if let current = pendingLocation ?? pointerLocation,
           abs(current.x - location.x) < 0.25,
           abs(current.y - location.y) < 0.25 {
            // Skip publishing, but still nudge the ramp in case strength
            // was driving back toward zero.
        } else {
            publishCoalesced(location)
        }
        beginRamp(to: 1)
    }

    /// Publishes at most one position per display frame. A position that
    /// arrives after a full frame of quiet is published immediately; during
    /// a burst the newest one is held and published when the frame is up,
    /// so the last position of a move is never dropped.
    private func publishCoalesced(_ location: CGPoint) {
        let sinceLastPublish = CACurrentMediaTime() - lastPublishTime
        if publishTimer == nil, sinceLastPublish >= frameInterval {
            publish(location)
            return
        }

        pendingLocation = location
        guard publishTimer == nil else { return }
        let timer = Timer(timeInterval: max(0, frameInterval - sinceLastPublish), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.publishPending()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        publishTimer = timer
    }

    private func publishPending() {
        publishTimer = nil
        guard let pending = pendingLocation else { return }
        pendingLocation = nil
        // Timers fire a little late. Counting the frame from when it was
        // due, not from when the timer ran, keeps a long move publishing
        // at the display rate instead of drifting below it.
        let now = CACurrentMediaTime()
        let due = lastPublishTime + frameInterval
        publish(pending, at: now - due < frameInterval ? due : now)
    }

    private func publish(_ location: CGPoint, at time: CFTimeInterval = CACurrentMediaTime()) {
        lastPublishTime = time
        pointerLocation = location
        if !isTrackingPointer {
            isTrackingPointer = true
        }
        onUpdate?()
    }

    private func discardPending() {
        publishTimer?.invalidate()
        publishTimer = nil
        pendingLocation = nil
    }

    /// Pointer has left the dock hit region. We keep the last known
    /// location so the cosine falloff has an anchor to shrink against
    /// during the ramp-down; once strength reaches zero the location is
    /// cleared by `tick()`.
    func clearPointer() {
        beginRamp(to: 0)
    }

    private func beginRamp(to target: CGFloat) {
        // Already heading to (or sitting at) this target: no-op.
        // Previously this restarted the timer on every mouseMoved once
        // the initial ramp had finished, which kept it firing at 120Hz
        // for the lifetime of the hover and pegged CPU.
        if rampTarget == target { return }
        rampSource = strength
        rampTarget = target
        rampStart = CACurrentMediaTime()
        startTimerIfNeeded()
    }

    private func startTimerIfNeeded() {
        guard rampTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        rampTimer = timer
    }

    private func tick() {
        let elapsed = CACurrentMediaTime() - rampStart
        let t = min(1, max(0, elapsed / Self.rampDuration))
        let eased = 1 - pow(1 - t, 2)
        let next = rampSource + (rampTarget - rampSource) * CGFloat(eased)
        if abs(next - strength) > 0.0001 {
            strength = next
            onUpdate?()
        }
        guard t >= 1 else { return }
        if abs(strength - rampTarget) > 0.0001 {
            strength = rampTarget
        }
        if rampTarget == 0 {
            // A held position must not be published after the pointer has
            // left, or tracking would restart with nothing driving it.
            discardPending()
            pointerLocation = nil
            if isTrackingPointer {
                isTrackingPointer = false
            }
        }
        rampTimer?.invalidate()
        rampTimer = nil
        onUpdate?()
    }
}
