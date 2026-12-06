//
//  PreferencesWindowController.swift
//  MyApp
//
//  Created by Aadhhar on 07/12/26.
//



import AppKit
import SwiftUI

@MainActor
final class PreferencesWindowController:
    NSObject, NSWindowDelegate {

    private var window: NSWindow?

    // MARK: - Window Creation

    private func createWindow() -> NSWindow {

        let window = NSWindow(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: 520,
                height: 480
            ),
            styleMask: [
                .titled,
                .closable
            ],
            backing: .buffered,
            defer: false
        )

        window.title = "LyricBar Settings"

        window.identifier =
            NSUserInterfaceItemIdentifier(
                "LyricBarPreferences"
            )

        window.isReleasedWhenClosed = false

        window.isRestorable = false

        window.delegate = self

        window.contentViewController =
            NSHostingController(
                rootView: PreferencesView()
            )

        window.center()

        return window
    }

    // MARK: - Window Presentation

    func show() {

        if window == nil {

            window = createWindow()
        }

        guard let window else {
            return
        }

        NSApp.activate(ignoringOtherApps: true)

        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Window Lifecycle

    func windowWillClose(
        _ notification: Notification
    ) {

        window?.contentViewController = nil

        window?.contentView = nil

        window = nil
    }
}
