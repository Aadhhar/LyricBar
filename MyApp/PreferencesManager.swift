
import Foundation
import Combine
import CoreGraphics

@MainActor
final class PreferencesManager: ObservableObject {

    static let shared = PreferencesManager()

    private let defaults = UserDefaults.standard

    // MARK: - Default Values

    enum Defaults {

        static let lyricsEnabled = true
        static let openDebuggerOnStartup = false
        static let hideOnHover = true

        static let fontSize: Double = 16
        static let wordScale: Double = 1.2

        static let activeOpacity: Double = 1.0
        static let inactiveOpacity: Double = 0.35
        static let upcomingWordOpacity: Double = 0.50

        static let lineSpacing: Double = 65
        static let wordSpacing: Double = 4

        static let anchorPosition: Double = 0.85

        static let fadeDuration: Double = 0.15

        static let frameRate: Int = 60
    }

    // MARK: - Supported Ranges

    enum Limits {

        static let fontSize: ClosedRange<Double> =
            12...24

        static let wordScale: ClosedRange<Double> =
            1.0...1.5

        static let opacity: ClosedRange<Double> =
            0...1

        static let lineSpacing: ClosedRange<Double> =
            20...150

        static let wordSpacing: ClosedRange<Double> =
            0...12

        static let anchorPosition: ClosedRange<Double> =
            0.15...0.85

        static let fadeDuration: ClosedRange<Double> =
            0...0.5

        static let frameRates = [24, 30, 60]
    }

    // MARK: - General

    @Published var lyricsEnabled: Bool {

        didSet {

            defaults.set(
                lyricsEnabled,
                forKey: "lyricsEnabled"
            )
        }
    }

    @Published var openDebuggerOnStartup: Bool {

        didSet {

            defaults.set(
                openDebuggerOnStartup,
                forKey: "openDebuggerOnStartup"
            )
        }
    }

    @Published var hideOnHover: Bool {

        didSet {

            defaults.set(
                hideOnHover,
                forKey: "hideOnHover"
            )
        }
    }

    // MARK: - Typography

    @Published var fontSize: Double {

        didSet {

            let corrected = Self.validated(
                fontSize,
                range: Limits.fontSize,
                fallback: Defaults.fontSize
            )

            if fontSize != corrected {

                fontSize = corrected
            }

            defaults.set(
                corrected,
                forKey: "fontSize"
            )
        }
    }

    @Published var wordScale: Double {

        didSet {

            let corrected = Self.validated(
                wordScale,
                range: Limits.wordScale,
                fallback: Defaults.wordScale
            )

            if wordScale != corrected {

                wordScale = corrected
            }

            defaults.set(
                corrected,
                forKey: "wordScale"
            )
        }
    }

    // MARK: - Opacity

    @Published var activeOpacity: Double {

        didSet {

            let corrected = Self.validated(
                activeOpacity,
                range: Limits.opacity,
                fallback: Defaults.activeOpacity
            )

            if activeOpacity != corrected {

                activeOpacity = corrected
            }

            defaults.set(
                corrected,
                forKey: "activeOpacity"
            )
        }
    }

    @Published var inactiveOpacity: Double {

        didSet {

            let corrected = Self.validated(
                inactiveOpacity,
                range: Limits.opacity,
                fallback: Defaults.inactiveOpacity
            )

            if inactiveOpacity != corrected {

                inactiveOpacity = corrected
            }

            defaults.set(
                corrected,
                forKey: "inactiveOpacity"
            )
        }
    }

    @Published var upcomingWordOpacity: Double {

        didSet {

            let corrected = Self.validated(
                upcomingWordOpacity,
                range: Limits.opacity,
                fallback: Defaults.upcomingWordOpacity
            )

            if upcomingWordOpacity != corrected {

                upcomingWordOpacity = corrected
            }

            defaults.set(
                corrected,
                forKey: "upcomingWordOpacity"
            )
        }
    }

    // MARK: - Layout

    @Published var lineSpacing: Double {

        didSet {

            let corrected = Self.validated(
                lineSpacing,
                range: Limits.lineSpacing,
                fallback: Defaults.lineSpacing
            )

            if lineSpacing != corrected {

                lineSpacing = corrected
            }

            defaults.set(
                corrected,
                forKey: "lineSpacing"
            )
        }
    }

    @Published var wordSpacing: Double {

        didSet {

            let corrected = Self.validated(
                wordSpacing,
                range: Limits.wordSpacing,
                fallback: Defaults.wordSpacing
            )

            if wordSpacing != corrected {

                wordSpacing = corrected
            }

            defaults.set(
                corrected,
                forKey: "wordSpacing"
            )
        }
    }

    @Published var anchorPosition: Double {

        didSet {

            let corrected = Self.validated(
                anchorPosition,
                range: Limits.anchorPosition,
                fallback: Defaults.anchorPosition
            )

            if anchorPosition != corrected {

                anchorPosition = corrected
            }

            defaults.set(
                corrected,
                forKey: "anchorPosition"
            )
        }
    }

    // MARK: - Animation

    @Published var fadeDuration: Double {

        didSet {

            let corrected = Self.validated(
                fadeDuration,
                range: Limits.fadeDuration,
                fallback: Defaults.fadeDuration
            )

            if fadeDuration != corrected {

                fadeDuration = corrected
            }

            defaults.set(
                corrected,
                forKey: "fadeDuration"
            )
        }
    }

    @Published var frameRate: Int {

        didSet {

            let corrected =
                Limits.frameRates.contains(frameRate)
                ? frameRate
                : Defaults.frameRate

            if frameRate != corrected {

                frameRate = corrected
            }

            defaults.set(
                corrected,
                forKey: "frameRate"
            )
        }
    }

    // MARK: - Diagnostics

    var lyricsFullyTransparent: Bool {

        activeOpacity == 0 &&
        inactiveOpacity == 0 &&
        upcomingWordOpacity == 0
    }

    var maximumWordFontSize: Double {

        fontSize * wordScale
    }

    // MARK: - Initialisation

    private init() {

        let defaults = UserDefaults.standard

        defaults.register(defaults: [

            "lyricsEnabled":
                Defaults.lyricsEnabled,

            "openDebuggerOnStartup":
                Defaults.openDebuggerOnStartup,

            "hideOnHover":
                Defaults.hideOnHover,

            "fontSize":
                Defaults.fontSize,

            "wordScale":
                Defaults.wordScale,

            "activeOpacity":
                Defaults.activeOpacity,

            "inactiveOpacity":
                Defaults.inactiveOpacity,

            "upcomingWordOpacity":
                Defaults.upcomingWordOpacity,

            "lineSpacing":
                Defaults.lineSpacing,

            "wordSpacing":
                Defaults.wordSpacing,

            "anchorPosition":
                Defaults.anchorPosition,

            "fadeDuration":
                Defaults.fadeDuration,

            "frameRate":
                Defaults.frameRate
        ])

        lyricsEnabled =
            defaults.bool(forKey: "lyricsEnabled")

        openDebuggerOnStartup =
            defaults.bool(forKey: "openDebuggerOnStartup")

        hideOnHover =
            defaults.bool(forKey: "hideOnHover")

        fontSize = Self.validated(
            defaults.double(forKey: "fontSize"),
            range: Limits.fontSize,
            fallback: Defaults.fontSize
        )

        wordScale = Self.validated(
            defaults.double(forKey: "wordScale"),
            range: Limits.wordScale,
            fallback: Defaults.wordScale
        )

        activeOpacity = Self.validated(
            defaults.double(forKey: "activeOpacity"),
            range: Limits.opacity,
            fallback: Defaults.activeOpacity
        )

        inactiveOpacity = Self.validated(
            defaults.double(forKey: "inactiveOpacity"),
            range: Limits.opacity,
            fallback: Defaults.inactiveOpacity
        )

        upcomingWordOpacity = Self.validated(
            defaults.double(forKey: "upcomingWordOpacity"),
            range: Limits.opacity,
            fallback: Defaults.upcomingWordOpacity
        )

        lineSpacing = Self.validated(
            defaults.double(forKey: "lineSpacing"),
            range: Limits.lineSpacing,
            fallback: Defaults.lineSpacing
        )

        wordSpacing = Self.validated(
            defaults.double(forKey: "wordSpacing"),
            range: Limits.wordSpacing,
            fallback: Defaults.wordSpacing
        )

        anchorPosition = Self.validated(
            defaults.double(forKey: "anchorPosition"),
            range: Limits.anchorPosition,
            fallback: Defaults.anchorPosition
        )

        fadeDuration = Self.validated(
            defaults.double(forKey: "fadeDuration"),
            range: Limits.fadeDuration,
            fallback: Defaults.fadeDuration
        )

        let savedFrameRate =
            defaults.integer(forKey: "frameRate")

        frameRate =
            Limits.frameRates.contains(savedFrameRate)
            ? savedFrameRate
            : Defaults.frameRate

        persistValidatedValues()
    }

    // MARK: - Validation

    private static func validated(
        _ value: Double,
        range: ClosedRange<Double>,
        fallback: Double
    ) -> Double {

        guard value.isFinite else {

            return fallback
        }

        return min(
            max(value, range.lowerBound),
            range.upperBound
        )
    }

    private func persistValidatedValues() {

        defaults.set(fontSize, forKey: "fontSize")

        defaults.set(wordScale, forKey: "wordScale")

        defaults.set(activeOpacity, forKey: "activeOpacity")

        defaults.set(inactiveOpacity, forKey: "inactiveOpacity")

        defaults.set(
            upcomingWordOpacity,
            forKey: "upcomingWordOpacity"
        )

        defaults.set(lineSpacing, forKey: "lineSpacing")

        defaults.set(wordSpacing, forKey: "wordSpacing")

        defaults.set(anchorPosition, forKey: "anchorPosition")

        defaults.set(fadeDuration, forKey: "fadeDuration")

        defaults.set(frameRate, forKey: "frameRate")
    }

    // MARK: - Reset Preferences

    func resetGeneral() {

        lyricsEnabled = Defaults.lyricsEnabled

        openDebuggerOnStartup =
            Defaults.openDebuggerOnStartup

        hideOnHover = Defaults.hideOnHover
    }

    func resetAppearance() {

        fontSize = Defaults.fontSize

        wordScale = Defaults.wordScale

        activeOpacity = Defaults.activeOpacity

        inactiveOpacity = Defaults.inactiveOpacity

        upcomingWordOpacity =
            Defaults.upcomingWordOpacity

        lineSpacing = Defaults.lineSpacing

        wordSpacing = Defaults.wordSpacing

        anchorPosition = Defaults.anchorPosition
    }

    func resetAnimation() {

        fadeDuration = Defaults.fadeDuration

        frameRate = Defaults.frameRate
    }

    func resetAll() {

        resetGeneral()

        resetAppearance()

        resetAnimation()
    }
}
