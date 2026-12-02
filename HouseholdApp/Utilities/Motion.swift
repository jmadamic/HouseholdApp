// Motion.swift
// Animations that respect Settings → Accessibility → Motion → Reduce Motion
// (WCAG 2.3.3). Use these for anything that moves, bounces or slides in.

import SwiftUI
import UIKit

/// `withAnimation`, but instant when Reduce Motion is on.
@discardableResult
func withMotion<Result>(_ animation: Animation? = .default, _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : animation, body)
}

/// True when decorative motion (a bounce, a pulsing symbol) should be skipped.
var prefersReducedMotion: Bool { UIAccessibility.isReduceMotionEnabled }
