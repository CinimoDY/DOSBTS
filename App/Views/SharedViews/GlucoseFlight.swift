//
//  GlucoseFlight.swift
//  DOSBTS
//
//  The glucose value glides between its large place on the Overview and its small
//  place on the other tabs.
//

import SwiftUI

/// Each tab is a screen of its own, so one view can't move between them
/// (`matchedGeometryEffect` doesn't reach across tabs). Instead the tab that appears
/// starts its own value where the previous tab showed it. The value on screen is always
/// the real one, and it always ends in its own place.
@MainActor
final class GlucoseFlight {
    enum Part { case value, trend }
    enum Place { case overview, strip }

    fileprivate var frames: [Part: [Place: CGRect]] = [:]
    fileprivate var shown: [Part: Place] = [:]

    /// How far from its own place a part is drawn. `progress` 0 is the start, 1 is its place.
    struct Offset: Equatable {
        let scale: CGFloat
        let x: CGFloat
        let y: CGFloat

        nonisolated init(from start: CGRect, to own: CGRect, progress: CGFloat) {
            guard start.height > 0, own.height > 0 else {
                (scale, x, y) = (1, 0, 0)
                return
            }
            let left = 1 - progress
            scale = 1 + (start.height / own.height - 1) * left
            x = (start.minX - own.minX) * left
            y = (start.minY - own.minY) * left
        }
    }
}

extension EnvironmentValues {
    @Entry var glucoseFlight: GlucoseFlight?
}

extension View {
    func glucoseFlight(_ part: GlucoseFlight.Part, at place: GlucoseFlight.Place) -> some View {
        modifier(GlucoseFlightModifier(part: part, place: place))
    }
}

private struct GlucoseFlightModifier: ViewModifier {
    @Environment(\.glucoseFlight) private var flight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let part: GlucoseFlight.Part
    let place: GlucoseFlight.Place

    @State private var start: CGRect?
    @State private var flights = 0

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: CGFloat(1), trigger: flights) { [start] view, progress in
                view.visualEffect { effect, geometry in
                    let own = geometry.frame(in: .global)
                    let offset = GlucoseFlight.Offset(from: start ?? own, to: own, progress: progress)
                    return effect
                        .scaleEffect(offset.scale, anchor: .topLeading)
                        .offset(x: offset.x, y: offset.y)
                }
            } keyframes: { _ in
                MoveKeyframe(0)
                CubicKeyframe(1, duration: AnimationTokens.durationLong)
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                flight?.frames[part, default: [:]][place] = frame
            }
            .onAppear {
                guard let flight else { return }
                let previous = flight.shown.updateValue(place, forKey: part)
                guard let previous, previous != place, !reduceMotion,
                      let frame = flight.frames[part]?[previous]
                else { return }
                start = frame
                flights += 1
            }
    }
}
