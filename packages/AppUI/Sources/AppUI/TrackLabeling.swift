import TimelineCore

/// Display labels for tracks. Video numbering counts down from the top
/// (V2 above V1); audio numbering counts up.
public enum TrackLabeling {
    public static func label(for track: Track, in tracks: [Track]) -> String {
        if !track.name.isEmpty {
            return track.name
        }
        switch track.kind {
        case .video:
            let videos = tracks.filter { $0.kind == .video }
            let ordinal = videos.firstIndex { $0.id == track.id } ?? 0
            return "V\(videos.count - ordinal)"
        case .audio:
            let audios = tracks.filter { $0.kind == .audio }
            let ordinal = audios.firstIndex { $0.id == track.id } ?? 0
            return "A\(ordinal + 1)"
        }
    }

    public static func subtitle(for track: Track) -> String {
        var parts = [track.kind == .video ? "视频" : "音频"]
        if track.isMuted {
            parts.append("静音")
        }
        if track.isHidden {
            parts.append("隐藏")
        }
        if track.isLocked {
            parts.append("锁定")
        }
        return parts.joined(separator: " · ")
    }
}
