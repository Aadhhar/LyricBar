
import SwiftUI
import AppKit

struct PreferencesView: View {

    @ObservedObject private var preferences =
        PreferencesManager.shared

    @ObservedObject private var loginItemManager =
        LoginItemManager.shared

    @State private var showResetConfirmation = false

    // MARK: - Display Information
    
    private var preferredScreen: NSScreen? {
        DisplayManager().preferredScreen()
    }

    private var menuBarHeight: CGFloat {

        if let screen = preferredScreen,

           let left = screen.auxiliaryTopLeftArea,

           let right = screen.auxiliaryTopRightArea {

            return min(
                left.height,
                right.height
            )
        }

        return 38
    }

    private var effectiveFontSize: CGFloat {

        MarqueeEngine.fittedFontSize(

            requestedSize:
                CGFloat(preferences.fontSize),

            wordScale:
                CGFloat(preferences.wordScale),

            availableHeight:
                menuBarHeight
        )
    }

    private var typographyIsAdjusted: Bool {

        effectiveFontSize <
            CGFloat(preferences.fontSize) - 0.01
    }

    private var anchorBehindNotch: Bool {

        guard let screen = preferredScreen,

              let left = screen.auxiliaryTopLeftArea,

              let right = screen.auxiliaryTopRightArea

        else {

            return false
        }

        let anchorX =
            screen.frame.minX +
            screen.frame.width *
            CGFloat(preferences.anchorPosition)

        return anchorX >= left.maxX &&
               anchorX <= right.minX
    }

    // MARK: - Main View

    var body: some View {

        TabView {

            generalTab
                .tabItem {

                    Label(
                        "General",
                        systemImage: "gear"
                    )
                }

            appearanceTab
                .tabItem {

                    Label(
                        "Appearance",
                        systemImage: "paintbrush"
                    )
                }

            animationTab
                .tabItem {

                    Label(
                        "Animation",
                        systemImage: "sparkles"
                    )
                }
        }
        .frame(width: 520, height: 480)

        .onAppear {

            loginItemManager.refreshStatus()
        }

        .onReceive(

            NotificationCenter.default.publisher(
                for: NSApplication.didBecomeActiveNotification
            )

        ) { _ in

            loginItemManager.refreshStatus()
        }

        .alert(
            "Restore All Defaults?",
            isPresented: $showResetConfirmation
        ) {

            Button(
                "Cancel",
                role: .cancel
            ) {}

            Button(
                "Restore Defaults",
                role: .destructive
            ) {

                preferences.resetAll()

                loginItemManager.setEnabled(false)
            }

        } message: {

            Text(
                "All appearance, animation and general preferences will be reset. Launch at login will also be disabled. Your cached lyrics and track timing offsets will not be deleted."
            )
        }
    }

    // MARK: - General

    private var generalTab: some View {

        Form {

            Section("Startup") {

                Toggle(
                    "Launch at login",
                    isOn: Binding(

                        get: {

                            loginItemManager.isEnabled ||
                            loginItemManager.requiresApproval
                        },

                        set: {

                            loginItemManager.setEnabled($0)
                        }
                    )
                )

                if loginItemManager.requiresApproval {

                    VStack(
                        alignment: .leading,
                        spacing: 8
                    ) {

                        Label(
                            "System approval required",
                            systemImage:
                                "exclamationmark.triangle"
                        )
                        .foregroundStyle(.orange)

                        Text(
                            "Allow LyricBar to open at login in System Settings."
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)

                        Button("Open System Settings") {

                            loginItemManager
                                .openSystemSettings()
                        }
                    }
                }

                if let error = loginItemManager.error {

                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }

                Toggle(
                    "Enable lyrics",
                    isOn: $preferences.lyricsEnabled
                )

                Toggle(
                    "Open debugger on startup",
                    isOn:
                        $preferences.openDebuggerOnStartup
                )
            }

            Section("Behaviour") {

                Toggle(
                    "Hide lyrics on menu bar hover",
                    isOn: $preferences.hideOnHover
                )
            }

            Section("Reset") {

                Button("Restore General Defaults") {

                    preferences.resetGeneral()

                    loginItemManager.setEnabled(false)
                }

                Button("Restore All Defaults…") {

                    showResetConfirmation = true
                }
                .foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Appearance

    private var appearanceTab: some View {

        Form {

            Section("Preview") {

                lyricsPreview

                if typographyIsAdjusted {

                    warning(
                        String(
                            format:
                                "Font automatically fitted to %.1f pt to prevent clipping.",
                            Double(effectiveFontSize)
                        )
                    )
                }

                if preferences.lyricsFullyTransparent {

                    warning(
                        "All opacity values are zero. Lyrics will not be displayed."
                    )
                }
            }

            Section("Typography") {

                preferenceSlider(
                    "Font size",
                    value: $preferences.fontSize,
                    range: PreferencesManager.Limits.fontSize,
                    step: 1,
                    format: "%.0f pt"
                )

                preferenceSlider(
                    "Active word scale",
                    value: $preferences.wordScale,
                    range: PreferencesManager.Limits.wordScale,
                    step: 0.05,
                    format: "%.2f×"
                )
            }

            Section("Opacity") {

                percentageSlider(
                    "Active lyrics",
                    value: $preferences.activeOpacity
                )

                percentageSlider(
                    "Inactive lyrics",
                    value: $preferences.inactiveOpacity
                )

                percentageSlider(
                    "Upcoming words",
                    value:
                        $preferences.upcomingWordOpacity
                )
            }

            Section("Layout") {

                preferenceSlider(
                    "Line spacing",
                    value: $preferences.lineSpacing,
                    range:
                        PreferencesManager.Limits.lineSpacing,
                    step: 5,
                    format: "%.0f pt"
                )

                preferenceSlider(
                    "Word spacing",
                    value: $preferences.wordSpacing,
                    range:
                        PreferencesManager.Limits.wordSpacing,
                    step: 1,
                    format: "%.0f pt"
                )

                percentageSlider(
                    "Anchor position",
                    value: $preferences.anchorPosition,
                    range:
                        PreferencesManager.Limits.anchorPosition
                )

                anchorPreview

                if anchorBehindNotch {

                    warning(
                        "The active lyric anchor is behind the notch."
                    )
                }
            }

            Section {

                Button("Restore Appearance Defaults") {

                    preferences.resetAppearance()
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Animation

    private var animationTab: some View {

        Form {

            Section("Rendering") {

                Picker(
                    "Frame rate",
                    selection: $preferences.frameRate
                ) {

                    Text("24 FPS").tag(24)

                    Text("30 FPS").tag(30)

                    Text("60 FPS").tag(60)
                }

                Text(
                    "Lower frame rates reduce rendering workload."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section("Transitions") {

                preferenceSlider(
                    "Visibility fade duration",
                    value: $preferences.fadeDuration,
                    range:
                        PreferencesManager.Limits.fadeDuration,
                    step: 0.05,
                    format: "%.2f s"
                )
            }

            Section {

                Button("Restore Animation Defaults") {

                    preferences.resetAnimation()
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Lyrics Preview

    private var lyricsPreview: some View {

        HStack(
            spacing: CGFloat(preferences.wordSpacing)
        ) {

            Text("Under")
                .opacity(preferences.inactiveOpacity)

            Text("the")
                .opacity(preferences.inactiveOpacity)

            Text("stars")
                .scaleEffect(
                    CGFloat(preferences.wordScale)
                )
                .opacity(preferences.activeOpacity)
                .padding(

                    .horizontal,

                    effectiveFontSize *
                    CGFloat(preferences.wordScale - 1) *
                    0.8
                )

            Text("we")
                .opacity(
                    preferences.upcomingWordOpacity
                )

            Text("dream")
                .opacity(
                    preferences.upcomingWordOpacity
                )
        }
        .font(
            .system(
                size: effectiveFontSize,
                weight: .medium
            )
        )
        .foregroundStyle(.white)
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .frame(height: menuBarHeight)
        .background(Color.black)
        .clipShape(
            RoundedRectangle(cornerRadius: 6)
        )
    }

    // MARK: - Anchor Preview

    private var anchorPreview: some View {

        GeometryReader { geometry in

            let width = geometry.size.width

            let anchorX = width *
                CGFloat(preferences.anchorPosition)

            ZStack(alignment: .topLeading) {

                RoundedRectangle(cornerRadius: 5)

                    .fill(Color.black)

                // Display the actual notch proportions.

                if let screen = preferredScreen,

                   let left = screen.auxiliaryTopLeftArea,

                   let right = screen.auxiliaryTopRightArea {

                    let leftRatio =

                        (left.maxX - screen.frame.minX) /

                        screen.frame.width

                    let notchRatio =

                        max(0, right.minX - left.maxX) /

                        screen.frame.width

                    RoundedRectangle(cornerRadius: 4)

                        .fill(Color.gray.opacity(0.45))

                        .frame(
                            width: width * notchRatio,
                            height: 18
                        )

                        .offset(
                            x: width * leftRatio
                        )
                }

                Rectangle()

                    .fill(
                        anchorBehindNotch
                            ? Color.orange
                            : Color.accentColor
                    )

                    .frame(width: 2, height: 26)

                    .offset(x: anchorX - 1)
            }
        }
        .frame(height: 26)
    }

    // MARK: - Warnings

    private func warning(
        _ message: String
    ) -> some View {

        Label(
            message,
            systemImage: "exclamationmark.triangle"
        )
        .font(.caption)
        .foregroundStyle(.orange)
        .fixedSize(
            horizontal: false,
            vertical: true
        )
    }

    // MARK: - Reusable Controls

    private func preferenceSlider(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        format: String
    ) -> some View {

        VStack(
            alignment: .leading,
            spacing: 6
        ) {

            HStack {

                Text(title)

                Spacer()

                Text(
                    String(
                        format: format,
                        value.wrappedValue
                    )
                )
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }

            Slider(
                value: value,
                in: range,
                step: step
            )
        }
    }

    private func percentageSlider(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double> = 0...1
    ) -> some View {

        VStack(
            alignment: .leading,
            spacing: 6
        ) {

            HStack {

                Text(title)

                Spacer()

                Text(
                    "\(Int((value.wrappedValue * 100).rounded()))%"
                )
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }

            Slider(
                value: value,
                in: range,
                step: 0.05
            )
        }
    }
}
