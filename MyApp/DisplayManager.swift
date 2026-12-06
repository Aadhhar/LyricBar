//
//  DisplayManager.swift
//  MyApp
//
//  Created by Aadhhar on 07/12/26.
//



import AppKit
import CoreGraphics

@MainActor
final class DisplayManager {

    // MARK: - Display Configuration

    struct Configuration: Equatable {

        let displayID: CGDirectDisplayID

        let screenFrame: NSRect

        let overlayFrames: [NSRect]

        let hasNotch: Bool

        var screenWidth: CGFloat {

            screenFrame.width
        }

        var overlayHeight: CGFloat {

            overlayFrames
                .map(\.height)
                .min() ?? 0
        }

        func horizontalOffset(
            for frame: NSRect
        ) -> CGFloat {

            frame.minX - screenFrame.minX
        }
    }

    // MARK: - Display Identification

    private func displayID(
        for screen: NSScreen
    ) -> CGDirectDisplayID? {

        let key = NSDeviceDescriptionKey(
            "NSScreenNumber"
        )

        guard let number =
            screen.deviceDescription[key] as? NSNumber

        else {

            return nil
        }

        return CGDirectDisplayID(
            number.uint32Value
        )
    }

    // MARK: - Display Selection

    func preferredScreen() -> NSScreen? {

        // Prefer the built-in MacBook display.

        if let builtIn = NSScreen.screens.first(
            where: { screen in

                guard let id = displayID(
                    for: screen
                ) else {

                    return false
                }

                return CGDisplayIsBuiltin(id) != 0
            }
        ) {

            return builtIn
        }

        // Desktop Macs and clamshell mode.

        return NSScreen.screens.first
    }

    // MARK: - Geometry

    func currentConfiguration() -> Configuration? {

        guard let screen = preferredScreen(),

              let id = displayID(for: screen)

        else {

            return nil
        }

        let screenFrame = screen.frame

        // MARK: Notched Display

        if let left = screen.auxiliaryTopLeftArea,

           let right = screen.auxiliaryTopRightArea,

           left.width > 0,

           right.width > 0 {

            return Configuration(

                displayID: id,

                screenFrame: screenFrame,

                overlayFrames: [left, right],

                hasNotch: true
            )
        }

        // MARK: Non-notched Display

        let menuBarHeight = min(

            screenFrame.height,

            max(
                1,
                NSStatusBar.system.thickness
            )
        )

        let overlayFrame = NSRect(

            x: screenFrame.minX,

            y: screenFrame.maxY -
                menuBarHeight,

            width: screenFrame.width,

            height: menuBarHeight
        )

        return Configuration(

            displayID: id,

            screenFrame: screenFrame,

            overlayFrames: [overlayFrame],

            hasNotch: false
        )
    }
}
