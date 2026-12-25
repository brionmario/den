// Ported from android/.../ui/TrackPanel.kt at 5570daf.
import DenCore
import DenServices
import SwiftUI
import Perception

/**
 * Audio and subtitles side by side. A tap picks a track and the panel stays
 * open, so both can be set; Find more online searches OpenSubtitles.
 */
struct PlayerTrackPanel: View {
    @Bindable var model: PlayerModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        WithPerceptionTracking {
            NavigationStack {
                Group {
                    if model.showSearch {
                        PlayerSubtitleSearch(model: model)
                    } else {
                        lists
                    }
                }
                .navigationTitle(model.showSearch ? "Find subtitles" : "Audio and subtitles")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if model.showSearch {
                        ToolbarItem(placement: .topBarLeading) {
                            Button { model.showSearch = false } label: { Label("Back", systemImage: "chevron.left") }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { dismiss() }.fontWeight(.semibold)
                    }
                }
            }
            .presentationDetents([.large])
            .presentationBackground(Palette.panel)
        }
    }

    private var lists: some View {
        let audio = model.labels(.audio)
        let subtitles = model.labels(.subtitle)
        let prefs = model.prefs
        return ScrollView {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 24) {
                    audioColumn(audio).frame(minWidth: 280)
                    subtitleColumn(subtitles, prefs).frame(minWidth: 280)
                }
                VStack(alignment: .leading, spacing: 24) {
                    audioColumn(audio)
                    subtitleColumn(subtitles, prefs)
                }
            }
            .padding(20)
        }
    }

    private func audioColumn(_ audio: [(track: Track, label: TrackLabel)]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            header("Audio")
            if audio.isEmpty {
                Text("No audio tracks this device can play.").font(.subheadline).foregroundStyle(Palette.muted).padding(.horizontal, 12)
            }
            ForEach(audio, id: \.track.id) { row in
                WithPerceptionTracking {
                    choice(row.label.primary, row.label.detail, selected: row.track.selected) { model.selectAudio(row.track.id) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func subtitleColumn(_ subtitles: [(track: Track, label: TrackLabel)], _ prefs: Prefs) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            header("Subtitles")
            choice("Off", nil, selected: subtitles.allSatisfy { !$0.track.selected }) { model.selectSubtitle(nil) }
            ForEach(subtitles, id: \.track.id) { row in
                WithPerceptionTracking {
                    choice(row.label.primary, row.label.detail, selected: row.track.selected) { model.selectSubtitle(row.track.id) }
                }
            }
            Divider().overlay(Palette.hairline).padding(.vertical, 6)
            row("magnifyingglass", "Find more online", "OpenSubtitles") {
                model.showSearch = true
                if case .found = model.search {} else { model.runSearch() }
            }
            if subtitles.contains(where: \.track.selected) {
                row("clock.arrow.circlepath", "Timing", SubtitleTiming.label(model.timing)) { model.openTiming() }
            }
            row("captions.bubble", "Style", prefs.subtitleStyle.label) { model.toggleSubtitleStyle() }
            HStack {
                Text("Size").foregroundStyle(Palette.text)
                Spacer()
                Picker("Size", selection: Binding(get: { model.prefs.subtitleSize }, set: { model.setSubtitleSize($0) })) {
                    ForEach(SubtitleSize.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func header(_ text: String) -> some View {
        Text(text).font(.title3.weight(.semibold)).foregroundStyle(Palette.text).padding(.horizontal, 12).padding(.bottom, 4)
    }

    private func choice(_ primary: String, _ detail: String?, selected: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Palette.accent).opacity(selected ? 1 : 0)
                VStack(alignment: .leading, spacing: 2) {
                    Text(primary).foregroundStyle(Palette.text).lineLimit(1)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(Palette.muted).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlayerRowStyle())
    }

    private func row(_ symbol: String, _ primary: String, _ detail: String?, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(Palette.muted).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(primary).foregroundStyle(Palette.text)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(Palette.muted) }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlayerRowStyle())
    }
}

/// OpenSubtitles results for what is playing, best first. A tap downloads and shows one.
struct PlayerSubtitleSearch: View {
    @Bindable var model: PlayerModel

    var body: some View {
        WithPerceptionTracking {
            let languages = model.prefs.subtitleLanguages.map { languageName($0) ?? $0 }.joined(separator: ", ")
            List {
                Section {
                    switch model.search {
                    case .idle, .searching:
                        HStack(spacing: 10) { ProgressView(); Text("Searching…").foregroundStyle(Palette.text) }
                    case .failed(let message, let settings):
                        Text(message).foregroundStyle(Palette.error)
                        if !settings { Button("Try again") { model.runSearch() } }
                    case .found(let results, let downloading, let error):
                        if let error { Text(error).foregroundStyle(Palette.error) }
                        if results.isEmpty {
                            Text("No subtitles found in these languages. Add languages in Settings › Subtitles and audio.").foregroundStyle(Palette.text)
                        }
                        ForEach(results, id: \.fileId) { s in
                            WithPerceptionTracking {
                                Button { if downloading == nil { model.addSubtitle(s) } } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(resultTitle(s)).foregroundStyle(Palette.text)
                                        Text(downloading == s.fileId ? "Downloading…" : resultDetail(s)).font(.footnote).foregroundStyle(Palette.muted).lineLimit(2)
                                    }
                                }
                                .disabled(downloading != nil && downloading != s.fileId)
                            }
                        }
                    }
                } header: {
                    Text("From OpenSubtitles in \(languages)")
                }
            }
            .scrollContentBackground(.hidden)
        }
    }

    private func resultTitle(_ s: Subtitle) -> String {
        var parts = [languageName(s.language) ?? s.language.uppercased()]
        if s.hearingImpaired { parts.append("SDH") }
        if s.foreignPartsOnly { parts.append("Foreign parts only") }
        if s.moviehashMatch { parts.append("Matches this file") }
        return parts.joined(separator: " · ")
    }

    private func resultDetail(_ s: Subtitle) -> String {
        var parts: [String] = []
        let release = s.release.trimmingCharacters(in: .whitespaces)
        if let name = release.isEmpty ? s.fileName : release { parts.append(name) }
        if s.aiTranslated { parts.append("AI translated") }
        let n = s.downloadCount
        parts.append(n >= 1_000_000 ? "\(n / 1_000_000)M downloads" : n >= 1_000 ? "\(n / 1_000)k downloads" : "\(n) downloads")
        return parts.joined(separator: " · ")
    }
}
