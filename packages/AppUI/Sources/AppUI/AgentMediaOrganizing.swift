import EditTools
import Foundation
import TimelineCore

extension TimelineDemoModel {
    // swiftlint:disable cyclomatic_complexity function_body_length
    /// Renames, moves or deletes an imported media file inside the project
    /// folder and keeps the live asset mapping and saved document in sync.
    ///
    /// This is a file-system operation rather than a timeline edit: clips keep
    /// their AssetID, so no timeline version bump or undo snapshot is involved.
    func organizeMediaTool(_ arguments: JSONValue) async throws -> String {
        guard let rawAsset = stringArgument("asset_id", arguments),
              let uuid = UUID(uuidString: rawAsset) else {
            throw BottomLayerFailure.message("organize_media 需要 asset_id。")
        }
        let assetID = AssetID(rawValue: uuid)
        guard let action = stringArgument("action", arguments) else {
            throw BottomLayerFailure.message("organize_media 需要 action：rename、move 或 delete。")
        }
        guard let original = assetURLs[assetID] else {
            throw BottomLayerFailure.message("素材不存在：\(rawAsset)。")
        }
        let root = bottomLayerRoot().standardizedFileURL.resolvingSymlinksInPath()
        let source = original.standardizedFileURL.resolvingSymlinksInPath()
        guard Self.isInsideOrganizedRoot(source, root: root) else {
            throw BottomLayerFailure.message(
                "只能整理当前工程目录（\(root.path)）内的素材；该素材位于工程目录外：\(source.path)。"
            )
        }
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw BottomLayerFailure.message("素材文件不存在：\(source.path)。")
        }
        let destination: URL
        switch action {
        case "rename":
            guard let rawName = stringArgument("name", arguments)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !rawName.isEmpty,
                !rawName.contains("/"),
                !rawName.contains("\\"),
                rawName != ".",
                rawName != ".." else {
                throw BottomLayerFailure.message("rename 需要不含路径分隔符的新文件名 name。")
            }
            let name = (rawName as NSString).pathExtension.isEmpty
                ? rawName + "." + source.pathExtension
                : rawName
            destination = source.deletingLastPathComponent().appendingPathComponent(name)
        case "move":
            guard let folder = stringArgument("folder", arguments)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !folder.isEmpty,
                !folder.hasPrefix("/"),
                !folder.split(separator: "/").contains("..") else {
                throw BottomLayerFailure.message("move 需要工程目录内的相对子目录 folder，例如「B-roll」。")
            }
            let directory = root.appendingPathComponent(folder, isDirectory: true)
                .standardizedFileURL
            guard Self.isInsideOrganizedRoot(directory, root: root) else {
                throw BottomLayerFailure.message("目标目录必须在工程目录内。")
            }
            destination = directory.appendingPathComponent(source.lastPathComponent)
        case "delete":
            let used = project.sequences
                .flatMap(\.tracks)
                .flatMap(\.clips)
                .contains { $0.assetID == assetID }
            guard !used else {
                throw BottomLayerFailure.message(
                    "素材仍被时间线片段引用，不能删除；先移除引用片段，或改为 rename / move。"
                )
            }
            try FileManager.default.removeItem(at: source)
            assetURLs.removeValue(forKey: assetID)
            assetDurations.removeValue(forKey: assetID)
            assetKinds.removeValue(forKey: assetID)
            persistBridgeEdit()
            return try jsonString([
                "asset_id": assetID.description,
                "action": action,
                "removed": source.path,
                "saved": projectURL != nil
            ])
        default:
            throw BottomLayerFailure.message("organize_media action 只能是 rename、move 或 delete。")
        }
        guard destination.standardizedFileURL != source else {
            throw BottomLayerFailure.message("目标位置与当前位置相同，无需整理。")
        }
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw BottomLayerFailure.message("目标文件已存在：\(destination.lastPathComponent)。")
        }
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.moveItem(at: source, to: destination)
        assetURLs[assetID] = destination
        persistBridgeEdit()
        return try jsonString([
            "asset_id": assetID.description,
            "action": action,
            "from": source.path,
            "url": destination.path,
            "saved": projectURL != nil
        ])
    }
    // swiftlint:enable cyclomatic_complexity function_body_length

    nonisolated static func isInsideOrganizedRoot(_ url: URL, root: URL) -> Bool {
        let target = url.standardizedFileURL.path
        let base = root.standardizedFileURL.path
        let prefix = base.hasSuffix("/") ? base : base + "/"
        return target.hasPrefix(prefix)
    }
}
