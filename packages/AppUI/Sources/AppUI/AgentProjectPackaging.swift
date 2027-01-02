import EditTools
import Foundation
import RenderPipeline
import TimelineCore

extension TimelineDemoModel {
    // swiftlint:disable function_body_length
    /// Copies the current project and every reachable referenced asset into a
    /// self-contained `.mnlepackage` folder next to the project.
    func exportProjectPackageTool(_ arguments: JSONValue) async throws -> String {
        let root = bottomLayerRoot().standardizedFileURL.resolvingSymlinksInPath()
        let rawName = stringArgument("output_name", arguments)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let baseName = rawName.isEmpty
            ? (projectURL?.deletingPathExtension().lastPathComponent ?? "工程")
            : rawName
        guard !baseName.contains("/"), !baseName.contains("\\"),
              baseName != ".", baseName != ".." else {
            throw BottomLayerFailure.message("output_name 不能包含路径分隔符。")
        }
        let package = root.appendingPathComponent("\(baseName).mnlepackage", isDirectory: true)
        guard !FileManager.default.fileExists(atPath: package.path) else {
            throw BottomLayerFailure.message("工程包已存在：\(package.lastPathComponent)。换一个 output_name。")
        }
        let media = package.appendingPathComponent("Media", isDirectory: true)
        var copiedAssets: [AssetID: URL] = [:]
        var usedNames = Set<String>()
        var missing: [String] = []
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        do {
            for (id, url) in assetURLs {
                let source = url.standardizedFileURL
                guard FileManager.default.fileExists(atPath: source.path) else {
                    missing.append(source.lastPathComponent)
                    continue
                }
                var name = source.lastPathComponent
                if usedNames.contains(name) {
                    name = "\(id.description.prefix(8))-\(name)"
                }
                usedNames.insert(name)
                let destination = media.appendingPathComponent(name)
                try FileManager.default.copyItem(at: source, to: destination)
                copiedAssets[id] = destination
            }
            let document = ProjectDocument(
                project: project,
                assetURLs: copiedAssets,
                durations: assetDurations,
                renderWidth: renderWidth,
                renderHeight: renderHeight
            )
            try ProjectDocumentStore.save(document, to: package.appendingPathComponent("Project.mnle"))
        } catch {
            try? FileManager.default.removeItem(at: package)
            throw BottomLayerFailure.message("导出工程包失败：\(error.localizedDescription)")
        }
        return try jsonString([
            "package_path": package.path,
            "assets": copiedAssets.count,
            "missing": missing
        ])
    }
    // swiftlint:enable function_body_length

    // swiftlint:disable function_body_length
    /// Opens a `.mnlepackage` produced by `export_project_package`, relinking
    /// any asset whose original absolute path/bookmark no longer resolves from
    /// the package's own Media folder.
    func importProjectPackageTool(_ arguments: JSONValue) async throws -> String {
        guard let rawPath = stringArgument("package_path", arguments), !rawPath.isEmpty else {
            throw BottomLayerFailure.message("import_project_package 需要 package_path。")
        }
        let root = bottomLayerRoot().standardizedFileURL.resolvingSymlinksInPath()
        let candidate = rawPath.hasPrefix("/")
            ? URL(fileURLWithPath: rawPath).standardizedFileURL
            : root.appendingPathComponent(rawPath).standardizedFileURL
        let package = candidate.resolvingSymlinksInPath()
        guard Self.isInsideOrganizedRoot(package, root: root) else {
            throw BottomLayerFailure.message("工程包必须位于当前工程目录（\(root.path)）内。")
        }
        let projectFile = package.appendingPathComponent("Project.mnle")
        let loaded = try ProjectDocumentStore.load(from: projectFile)
        let media = package.appendingPathComponent("Media", isDirectory: true)
        var missing: [String] = []
        var references: [AssetReference] = []
        for reference in loaded.document.assets {
            var resolved = loaded.assets[reference.id]
            if resolved == nil || !mediaContains(media, url: resolved) {
                let fallback = media.appendingPathComponent(reference.displayName)
                resolved = FileManager.default.fileExists(atPath: fallback.path) ? fallback : nil
            }
            guard let resolved else {
                missing.append(reference.displayName)
                continue
            }
            references.append(
                AssetReference(id: reference.id, url: resolved, duration: reference.duration)
            )
        }
        guard missing.isEmpty else {
            throw BottomLayerFailure.message(
                "工程包缺少 \(missing.count) 个素材文件，无法完整打开：\(missing.joined(separator: "、"))。"
            )
        }
        let document = ProjectDocument(
            project: loaded.document.project,
            assets: references,
            modifiedAt: .now,
            renderWidth: loaded.document.renderWidth,
            renderHeight: loaded.document.renderHeight
        )
        try ProjectDocumentStore.save(document, to: projectFile)
        loadProject(from: projectFile)
        guard projectURL == projectFile else {
            throw BottomLayerFailure.message("工程包内容已校验，但打开失败；请检查时间线数据。")
        }
        return try jsonString([
            "project_path": projectFile.path,
            "assets": references.count,
            "sequences": project.sequences.count
        ])
    }
    // swiftlint:enable function_body_length

    private func mediaContains(_ media: URL, url: URL?) -> Bool {
        guard let url else { return false }
        return Self.isInsideOrganizedRoot(
            url.standardizedFileURL.resolvingSymlinksInPath(),
            root: media.standardizedFileURL.resolvingSymlinksInPath()
        )
    }
}
