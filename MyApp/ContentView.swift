
import SwiftUI

struct ContentView: View {

    @EnvironmentObject
    private var manager: PlaybackManager

    @EnvironmentObject
    private var lyrics: LyricsManager

    var body: some View {

        VStack(alignment: .leading, spacing: 16) {

            Text("LyricBar")
                .font(.largeTitle.bold())

            Text("Playback & Lyrics Debugger")
                .foregroundStyle(.secondary)

            Divider()

            if let song = manager.playback {

                Text(song.title)
                    .font(.title2.bold())

                Text(song.artist)
                    .font(.headline)

                Text(song.album)
                    .foregroundStyle(.secondary)

                ProgressView(
                    value: song.position,
                    total: max(song.duration, 1)
                )

                HStack {

                    Text(formatTime(song.position))

                    Spacer()

                    Text(formatTime(song.duration))
                }
                .monospacedDigit()

                Text("State: \(song.state.rawValue)")

                Divider()

                lyricsSection(song: song)

            } else if let error = manager.error {

                Text(error)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)

            } else {

                Text("No Spotify playback detected")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(width: 500, height: 620)
    }

    // MARK: - Lyrics Section

    @ViewBuilder
    private func lyricsSection(
        song: PlaybackInfo
    ) -> some View {

        HStack {

            Button {

                lyrics.refreshLyrics(for: song)

            } label: {

                Label(
                    "Refresh Lyrics",
                    systemImage: "arrow.clockwise"
                )
            }
            .disabled(
                lyrics.isRefreshing ||
                lyrics.isLoading
            )

            if lyrics.isRefreshing {

                ProgressView()
                    .controlSize(.small)

                Text("Checking for better lyrics...")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }

        if let refreshError = lyrics.refreshError {

            Text(refreshError)
                .font(.caption)
                .foregroundStyle(.orange)
        }

        if lyrics.isLoading {

            ProgressView("Fetching lyrics...")

        } else if !lyrics.lines.isEmpty {

            syncIndicator

            offsetControls

            SyncedLyricsView(
                song: song,
                lines: lyrics.lines,
                offset: lyrics.trackOffset
            )

        } else if let plain = lyrics.plainLyrics,
                  !plain.isEmpty {

            Text("Unsynchronised lyrics")
                .foregroundStyle(.orange)

            ScrollView {

                Text(plain)
                    .textSelection(.enabled)
            }

        } else {

            Text(
                lyrics.error ??
                "No lyrics available"
            )
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Synchronisation Indicator

    private var syncIndicator: some View {

        let wordSyncAvailable =
            lyrics.lines.contains {
                $0.hasWordSync
            }

        return HStack(spacing: 6) {

            Image(
                systemName: wordSyncAvailable
                    ? "waveform"
                    : "text.alignleft"
            )

            Text(
                wordSyncAvailable
                    ? "Word synchronised"
                    : "Line synchronised"
            )
        }
        .font(.caption)
        .foregroundStyle(
            wordSyncAvailable
                ? Color.green
                : Color.secondary
        )
    }

    // MARK: - Timing Offset Controls

    private var offsetControls: some View {

        HStack(spacing: 12) {

            Button("-0.5s") {

                lyrics.adjustOffset(by: -0.5)
            }

            Button("-0.1s") {

                lyrics.adjustOffset(by: -0.1)
            }

            Spacer()

            Text(
                String(
                    format: "%+.1f s",
                    lyrics.trackOffset
                )
            )
            .monospacedDigit()

            Spacer()

            Button("+0.1s") {

                lyrics.adjustOffset(by: 0.1)
            }

            Button("+0.5s") {

                lyrics.adjustOffset(by: 0.5)
            }

            Button("Reset") {

                lyrics.resetOffset()
            }
        }
    }

    private func formatTime(
        _ seconds: TimeInterval
    ) -> String {

        let value = Int(max(0, seconds))

        return String(
            format: "%d:%02d",
            value / 60,
            value % 60
        )
    }
}

// MARK: - Isolated Lyrics Timeline

private struct SyncedLyricsView: View {

    let song: PlaybackInfo

    let lines: [LyricsLine]

    let offset: TimeInterval

    var body: some View {

        TimelineView(

            .animation(
                minimumInterval: 0.25,
                paused: song.state != .playing
            )

        ) { _ in

            let position =
                song.estimatedPosition + offset

            let activeIndex =
                currentLineIndex(at: position)

            LyricsListView(
                lines: lines,
                activeIndex: activeIndex
            )
            .equatable()
        }
    }

    // MARK: - Binary Search

    private func currentLineIndex(
        at position: TimeInterval
    ) -> Int? {

        var low = 0

        var high = lines.count

        while low < high {

            let mid = low + (high - low) / 2

            if lines[mid].timestamp <= position {

                low = mid + 1

            } else {

                high = mid
            }
        }

        return low > 0 ? low - 1 : nil
    }
}

// MARK: - Equatable Lyrics List

private struct LyricsListView: View, Equatable {

    let lines: [LyricsLine]

    let activeIndex: Int?

    nonisolated static func == (
        lhs: LyricsListView,
        rhs: LyricsListView
    ) -> Bool {

        lhs.activeIndex == rhs.activeIndex &&
        lhs.lines == rhs.lines
    }

    var body: some View {

        ScrollViewReader { proxy in

            ScrollView {

                LazyVStack(
                    alignment: .leading,
                    spacing: 12
                ) {

                    ForEach(
                        lines.indices,
                        id: \.self
                    ) { index in

                        LyricRow(
                            line: lines[index],
                            isActive: activeIndex == index
                        )
                        .equatable()
                        .id(index)
                    }
                }
            }
            .onChange(
                of: activeIndex,
                initial: true
            ) { _, newIndex in

                guard let newIndex else {
                    return
                }

                withAnimation(
                    .easeInOut(duration: 0.3)
                ) {

                    proxy.scrollTo(
                        newIndex,
                        anchor: .center
                    )
                }
            }
        }
    }
}

// MARK: - Individual Lyric Row

private struct LyricRow: View, Equatable {

    let line: LyricsLine

    let isActive: Bool

    nonisolated static func == (
        lhs: LyricRow,
        rhs: LyricRow
    ) -> Bool {

        lhs.line == rhs.line &&
        lhs.isActive == rhs.isActive
    }

    var body: some View {

        HStack(alignment: .top) {

            Text(formatTime(line.timestamp))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 45)

            Text(
                line.text.isEmpty
                    ? "♪"
                    : line.text
            )
            .font(
                .system(
                    size: 15,
                    weight: isActive
                        ? .bold
                        : .regular
                )
            )
            .foregroundStyle(
                isActive
                    ? Color.green
                    : Color.secondary
            )
        }
    }

    private func formatTime(
        _ seconds: TimeInterval
    ) -> String {

        let value = Int(max(0, seconds))

        return String(
            format: "%d:%02d",
            value / 60,
            value % 60
        )
    }
}
