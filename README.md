# LyricBar

A lightweight native macOS utility that displays synchronised Spotify lyrics directly in your menu bar.

## Features

- Smooth, horizontally scrolling lyrics.
- Word-level and line-level synchronisation.
- Seamless lyrics across both sides of the MacBook notch.
- Automatic hiding when interacting with the menu bar.
- Customisable typography, opacity, spacing and positioning.
- Configurable 24, 30 and 60 FPS rendering.
- Persistent lyrics caching.
- Per-track timing corrections.
- Launch at login.
- Automatic network recovery.
- Sleep and wake recovery.
- Dynamic display management.

## Requirements

- Apple Silicon Mac.
- macOS 14 Sonoma or newer.
- Spotify desktop application.
- Internet connection for retrieving uncached lyrics.

## Installation

1. Download the latest DMG from GitHub Releases.
2. Open the DMG.
3. Drag LyricBar into Applications.
4. Launch LyricBar.
5. Allow LyricBar to control Spotify when prompted.

LyricBar is currently ad-hoc signed and has not been notarised by Apple. macOS may require manual approval through System Settings → Privacy & Security.

## Usage

Start playing a song in Spotify. LyricBar automatically retrieves available synchronised lyrics and displays them in the menu bar.

Use the LyricBar status bar icon to access settings, refresh lyrics, toggle visibility or open the debugger.

## Technology

- Swift
- SwiftUI
- AppKit
- Core Animation
- Combine
- ServiceManagement
- LRCLIB
- Yams

## Compatibility

Developed and tested on Apple Silicon. Compatibility with older macOS versions and non-notched displays has not been extensively tested.

## Author

Aadhhar

LyricBar is an independent project and is not affiliated with Spotify or Apple.
