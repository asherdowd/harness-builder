//
//  ActionBar.swift
//  Harness Builder
//
//  The bottom action bar's look, shared by the main screen (+ Plug · Test
//  harness · ⋯) and the plug sheet (Edit · Test plug · ⋯), so the bar looks
//  the same whether or not a plug is open.
//

import SwiftUI

/// A full-height button in the bottom action bar; the buttons share the width. `primary` is the amber one.
struct ActionBarButtonStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(primary ? Palette.amberText : Palette.chipText)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 12).fill(primary ? Palette.amber : Palette.chipFill))
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
    }
}

/// The "⋯" label at the end of the bar.
struct ActionBarMoreLabel: View {
    var body: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(Palette.chipText)
            .frame(width: 48, height: 48)
            .background(RoundedRectangle(cornerRadius: 12).fill(Palette.chipFill))
    }
}

extension View {
    /// The bar's padding and background, with a divider on top.
    func actionBarBackground() -> some View {
        self
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity)
            .background(Palette.surface)
            .overlay(alignment: .top) { Divider().overlay(Palette.divider) }
    }
}
