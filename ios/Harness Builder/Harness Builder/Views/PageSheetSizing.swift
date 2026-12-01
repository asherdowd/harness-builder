//
//  PageSheetSizing.swift
//  Harness Builder
//
//  On iPad a sheet is a small floating window by default, which makes the long
//  plug editor scroll a lot. From iOS 18 a sheet can ask for the taller "page"
//  size. Earlier versions, and iPhone, are unchanged.
//

import SwiftUI
import UIKit

extension View {
    @ViewBuilder
    func pageSizedSheet() -> some View {
        if #available(iOS 18.0, *) {
            self.presentationSizing(.page)
        } else {
            self
        }
    }
}

/// Sheets open at a short height on iPad, which hid the plug picture and the
/// Export button. These heights are used on iPad only; iPhone is unchanged.
enum SheetHeight {
    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    /// Starting height of the plug sheet: a little taller on iPad.
    static var plugStart: CGFloat { isPad ? 0.62 : 0.46 }
}
