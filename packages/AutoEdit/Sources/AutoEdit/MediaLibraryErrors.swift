import Foundation

extension MediaLibraryService {
    enum Operation {
        case analyze(assetID: String)
        case search
        case status
    }

    /// Analyzes one asset. Silent B-roll has no audio to transcribe: when both
    /// transcription and embedding were requested, retry visuals-only so the
    /// visual index still receives its scenes instead of failing the import.
    static func analyzeAsset(
        client: any MediaLibrarySemanticClient,
        asset: MediaAsset,
        transcribe: Bool,
        embed: Bool
    ) throws(MediaLibraryError) -> SemanticAnalysis {
        do {
            return try client.analyze(
                assetID: asset.id,
                path: asset.url,
                transcribe: transcribe,
                embed: embed
            )
        } catch {
            if transcribe, embed, let semantic = error as? SemanticError, isNoAudio(semantic) {
                do {
                    return try client.analyze(
                        assetID: asset.id,
                        path: asset.url,
                        transcribe: false,
                        embed: embed
                    )
                } catch {
                    throw map(error, operation: .analyze(assetID: asset.id.description))
                }
            }
            throw map(error, operation: .analyze(assetID: asset.id.description))
        }
    }

    static func mapLaunch(_ error: SemanticSidecarError) -> MediaLibraryError {
        switch error {
        case .repoNotFound:
            .repositoryNotFound
        case let .servicesMissing(url):
            .servicesMissing(url.path)
        case let .launchFailed(text):
            .sidecarLaunchFailed(text)
        case let .notReady(text):
            .sidecarNotReady(text)
        }
    }

    static func map(_ error: any Error, operation: Operation) -> MediaLibraryError {
        if let libraryError = error as? MediaLibraryError {
            return libraryError
        }
        guard let semantic = error as? SemanticError else {
            return .invalidResponse(String(describing: error))
        }
        switch semantic {
        case let .unavailable(text), let .transport(text):
            return .sidecarUnavailable(text)
        case let .decoding(text):
            return .invalidResponse(text)
        case let .server(code, message):
            return mapServer(code: code, message: message, operation: operation)
        }
    }

    private static func isNoAudio(_ error: SemanticError) -> Bool {
        if case let .server(code, _) = error {
            return code == "no_audio"
        }
        return false
    }

    private static func mapServer(
        code: String,
        message: String,
        operation: Operation
    ) -> MediaLibraryError {
        // Model load failures surface from the sidecar as internal_error; a
        // zero embedding is embedding_failed. Both are model failures rather
        // than a bad asset or query.
        if code == "embedding_failed" || code == "internal_error" {
            return .modelFailure(code: code, message: message)
        }
        switch operation {
        case let .analyze(assetID):
            return .analysisFailed(assetID: assetID, code: code, message: message)
        case .search:
            return .searchFailed(code: code, message: message)
        case .status:
            return .sidecarUnavailable("\(code): \(message)")
        }
    }
}
