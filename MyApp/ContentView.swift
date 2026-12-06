
import SwiftUI

struct ContentView: View {

    @EnvironmentObject private var manager: PlaybackManager
    @EnvironmentObject private var lyrics: LyricsManager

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
                lyrics.isRefreshing || lyrics.isLoading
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
            let wordSyncAvailable = lyrics.lines.contains {
                $0.hasWordSync
            }

            HStack(spacing: 6) {

                Image(systemName: wordSyncAvailable
                      ? "waveform"
                      : "text.alignleft")

                Text(wordSyncAvailable
                     ? "Word synchronised"
                     : "Line synchronised")
            }
            .font(.caption)
            .foregroundStyle(
                wordSyncAvailable ? Color.green : Color.secondary
            )
            
            HStack(spacing: 12) {

                Button("-0.5s") {
                    lyrics.adjustOffset(by: -0.5)
                }

                Button("-0.1s") {
                    lyrics.adjustOffset(by: -0.1)
                }

                Spacer()

                Text(String(
                    format: "%+.1f s",
                    lyrics.trackOffset
                ))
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
            
            TimelineView(
                .periodic(from: .now, by: 0.1)
            ) { _ in

                let activeIndex = lyrics.currentLineIndex(
                    at: song.estimatedPosition
                )

                ScrollViewReader { proxy in

                    ScrollView {

                        LazyVStack(
                            alignment: .leading,
                            spacing: 12
                        ) {

                            ForEach(
                                lyrics.lines.indices,
                                id: \.self
                            ) { index in

                                let line = lyrics.lines[index]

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
                                            weight: activeIndex == index
                                                ? .bold
                                                : .regular
                                        )
                                    )
                                    .foregroundStyle(
                                        activeIndex == index
                                            ? Color.green
                                            : Color.secondary
                                    )
                                }
                                .id(index)
                            }
                        }
                    }
                    .onChange(
                        of: activeIndex,
                        initial: true
                    ) { _, newIndex in

                        if let newIndex {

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

        } else if let plain = lyrics.plainLyrics,
                  !plain.isEmpty {

            Text("Unsynchronised lyrics")
                .foregroundStyle(.orange)

            ScrollView {
                Text(plain)
                    .textSelection(.enabled)
            }

        } else {

            Text(lyrics.error ?? "No lyrics available")
                .foregroundStyle(.secondary)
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
