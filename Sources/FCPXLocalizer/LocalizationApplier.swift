import Foundation

actor LocalizationApplier {
    private let backupRoot: URL
    private let fileManager = FileManager.default

    init(backupRoot: URL? = nil) {
        if let backupRoot {
            self.backupRoot = backupRoot
        } else {
            self.backupRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("FCPXLocalizer/Backups", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.backupRoot, withIntermediateDirectories: true)
    }

    func apply(entries: [TranslationEntry], createBackup: Bool = true) -> ApplyReport {
        var report = ApplyReport()
        let ready = entries.filter(\.isReady)
        guard !ready.isEmpty else { return report }

        let operationID = UUID().uuidString
        let operationDirectory = backupRoot.appendingPathComponent(operationID, isDirectory: true)
        let filesDirectory = operationDirectory.appendingPathComponent("Files", isDirectory: true)
        if createBackup {
            do {
                try fileManager.createDirectory(at: filesDirectory, withIntermediateDirectories: true)
            } catch {
                report.errors.append("无法创建备份目录：\(error.localizedDescription)")
                return report
            }
        }

        var backups: [FileBackup] = []
        var backedUpPaths = Set<String>()
        var changedFilePaths = Set<String>()
        var renames: [RenameRecord] = []

        var renameCandidates: [TranslationOccurrence] = []
        var seenRenamePaths = Set<String>()
        var reservedDestinations = Set<String>()
        for entry in ready where entry.kind != .parameter {
            for occurrence in entry.occurrences where !seenRenamePaths.contains(occurrence.path) {
                let source = URL(fileURLWithPath: occurrence.path)
                let destinationName = entry.cleanTranslation + TextRules.localizedSuffix(source.lastPathComponent)
                let destination = source.deletingLastPathComponent().appendingPathComponent(destinationName)
                let sourceKey = source.standardizedFileURL.path
                let destinationKey = destination.standardizedFileURL.path.lowercased()
                guard fileManager.fileExists(atPath: source.path) else {
                    report.errors.append("\(entry.original)：目录已不存在")
                    seenRenamePaths.insert(occurrence.path)
                    continue
                }
                guard !fileManager.fileExists(atPath: destination.path) else {
                    report.errors.append("\(entry.original)：目标名称“\(entry.cleanTranslation)”已存在")
                    seenRenamePaths.insert(occurrence.path)
                    continue
                }
                guard reservedDestinations.insert(destinationKey).inserted else {
                    report.errors.append("\(entry.original)：多个项目使用了相同目标名称")
                    seenRenamePaths.insert(occurrence.path)
                    continue
                }
                guard sourceKey != destination.standardizedFileURL.path else {
                    seenRenamePaths.insert(occurrence.path)
                    continue
                }
                renameCandidates.append(occurrence)
                seenRenamePaths.insert(occurrence.path)
            }
        }
        let renameTranslations = Dictionary(
            ready.filter { $0.kind != .parameter }.flatMap { entry in
                entry.occurrences.map { ($0.path, entry.cleanTranslation) }
            },
            uniquingKeysWith: { first, _ in first }
        )

        var parameterMap: [String: [String: String]] = [:]
        for entry in ready where entry.kind == .parameter {
            for occurrence in entry.occurrences {
                parameterMap[occurrence.path, default: [:]][entry.original] = entry.cleanTranslation
            }
        }

        for path in parameterMap.keys.sorted() {
            if Task.isCancelled { break }
            let url = URL(fileURLWithPath: path)
            do {
                let original = try TemplateEngine.read(url)
                let replaced = TemplateEngine.replacingParameters(in: original, translations: parameterMap[path] ?? [:])
                guard replaced.count > 0 else { continue }
                if createBackup {
                    try backupFile(
                        url,
                        filesDirectory: filesDirectory,
                        index: backups.count,
                        backups: &backups,
                        backedUpPaths: &backedUpPaths
                    )
                }
                try TemplateEngine.writePreservingAttributes(replaced.text, to: url)
                changedFilePaths.insert(path)
                report.changedParameters += replaced.count
            } catch {
                report.errors.append("\(url.lastPathComponent)：\(error.localizedDescription)")
            }
        }

        let groupPaths = Dictionary(grouping: renameCandidates, by: { $0.path }).keys.filter { path in
            ready.contains { $0.kind == .group && $0.occurrences.contains(where: { $0.path == path }) }
        }
        for path in groupPaths.sorted() {
            guard let translated = renameTranslations[path] else { continue }
            let groupURL = URL(fileURLWithPath: path)
            let matchingNames: Set<String> = [groupURL.lastPathComponent]
            for file in TemplateEngine.templateFiles(in: groupURL) {
                do {
                    let original = try TemplateEngine.read(file)
                    let replaced = TemplateEngine.replacingTheme(in: original, matching: matchingNames, newName: translated)
                    guard replaced.changed else { continue }
                    if createBackup {
                        try backupFile(
                            file,
                            filesDirectory: filesDirectory,
                            index: backups.count,
                            backups: &backups,
                            backedUpPaths: &backedUpPaths
                        )
                    }
                    try TemplateEngine.writePreservingAttributes(replaced.text, to: file)
                    changedFilePaths.insert(file.path)
                } catch {
                    report.errors.append("更新分组信息 \(file.lastPathComponent)：\(error.localizedDescription)")
                }
            }
        }

        let orderedRenames = renameCandidates.sorted {
            let leftDepth = URL(fileURLWithPath: $0.path).pathComponents.count
            let rightDepth = URL(fileURLWithPath: $1.path).pathComponents.count
            if leftDepth != rightDepth { return leftDepth > rightDepth }
            return $0.path > $1.path
        }
        for occurrence in orderedRenames {
            if Task.isCancelled { break }
            guard let translated = renameTranslations[occurrence.path] else { continue }
            let source = URL(fileURLWithPath: occurrence.path)
            let destination = source.deletingLastPathComponent()
                .appendingPathComponent(translated + TextRules.localizedSuffix(source.lastPathComponent))
            do {
                try fileManager.moveItem(at: source, to: destination)
                renames.append(RenameRecord(oldPath: source.path, newPath: destination.path))
                report.renamedItems += 1
                if ready.contains(where: { $0.kind == .template && $0.occurrences.contains(where: { $0.path == occurrence.path }) }) {
                    renameInnerTemplateFiles(
                        in: destination,
                        oldBase: TextRules.displayBase(source.lastPathComponent),
                        newBase: translated,
                        renames: &renames,
                        report: &report
                    )
                }
            } catch {
                report.errors.append("重命名 \(source.lastPathComponent)：\(error.localizedDescription)")
            }
        }

        report.changedFiles = changedFilePaths.count
        guard report.changedFiles > 0 || !renames.isEmpty else {
            if createBackup { try? fileManager.removeItem(at: operationDirectory) }
            return report
        }
        // 直接应用：不生成备份清单，也就无法还原。
        guard createBackup else { return report }

        let operation = BackupOperation(
            id: operationID,
            date: Date(),
            summary: "\(report.changedParameters) 个参数 · \(report.renamedItems) 个名称",
            files: backups,
            renames: renames,
            restored: false
        )
        do {
            try saveManifest(operation, in: operationDirectory)
            report.operationID = operationID
        } catch {
            report.errors.append("汉化已写入，但备份清单保存失败：\(error.localizedDescription)")
        }
        return report
    }

    func operations() -> [BackupOperation] {
        let directories = (try? fileManager.contentsOfDirectory(
            at: backupRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return directories.compactMap { directory in
            let manifest = directory.appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: manifest) else { return nil }
            return try? decoder.decode(BackupOperation.self, from: data)
        }.sorted { $0.date > $1.date }
    }

    func restore(operationID: String) throws -> [String] {
        let operationDirectory = backupRoot.appendingPathComponent(operationID, isDirectory: true)
        let manifestURL = operationDirectory.appendingPathComponent("manifest.json")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var operation = try decoder.decode(BackupOperation.self, from: Data(contentsOf: manifestURL))
        guard !operation.restored else { return [] }
        var errors: [String] = []

        for record in operation.renames.reversed() {
            let oldURL = URL(fileURLWithPath: record.oldPath)
            let newURL = URL(fileURLWithPath: record.newPath)
            do {
                guard fileManager.fileExists(atPath: newURL.path) else {
                    if fileManager.fileExists(atPath: oldURL.path) { continue }
                    throw CocoaError(.fileNoSuchFile)
                }
                guard !fileManager.fileExists(atPath: oldURL.path) else {
                    throw CocoaError(.fileWriteFileExists)
                }
                try fileManager.moveItem(at: newURL, to: oldURL)
            } catch {
                errors.append("恢复名称 \(newURL.lastPathComponent)：\(error.localizedDescription)")
            }
        }

        for backup in operation.files {
            let source = URL(fileURLWithPath: backup.backupPath)
            let destination = URL(fileURLWithPath: backup.originalPath)
            do {
                let data = try Data(contentsOf: source)
                try data.write(to: destination, options: .atomic)
                if let attributes = try? fileManager.attributesOfItem(atPath: source.path),
                   let permissions = attributes[.posixPermissions] {
                    try? fileManager.setAttributes([.posixPermissions: permissions], ofItemAtPath: destination.path)
                }
            } catch {
                errors.append("恢复文件 \(destination.lastPathComponent)：\(error.localizedDescription)")
            }
        }

        if errors.isEmpty {
            operation.restored = true
            try saveManifest(operation, in: operationDirectory)
        }
        return errors
    }

    private func backupFile(
        _ url: URL,
        filesDirectory: URL,
        index: Int,
        backups: inout [FileBackup],
        backedUpPaths: inout Set<String>
    ) throws {
        guard !backedUpPaths.contains(url.path) else { return }
        let fileName = String(format: "%06d", index) + "." + url.pathExtension
        let destination = filesDirectory.appendingPathComponent(fileName)
        try fileManager.copyItem(at: url, to: destination)
        backedUpPaths.insert(url.path)
        backups.append(FileBackup(originalPath: url.path, backupPath: destination.path))
    }

    private func renameInnerTemplateFiles(
        in directory: URL,
        oldBase: String,
        newBase: String,
        renames: inout [RenameRecord],
        report: inout ApplyReport
    ) {
        let files = TemplateEngine.directTemplateFiles(in: directory)
        for file in files {
            let base = file.deletingPathExtension().lastPathComponent
            guard base == oldBase || files.count == 1 else { continue }
            let destination = directory.appendingPathComponent(newBase).appendingPathExtension(file.pathExtension)
            guard !fileManager.fileExists(atPath: destination.path) else {
                report.errors.append("内部模板文件“\(destination.lastPathComponent)”已存在，未重命名")
                continue
            }
            do {
                try fileManager.moveItem(at: file, to: destination)
                renames.append(RenameRecord(oldPath: file.path, newPath: destination.path))
            } catch {
                report.errors.append("重命名内部模板文件：\(error.localizedDescription)")
            }
        }
    }

    private func saveManifest(_ operation: BackupOperation, in directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(operation)
        try data.write(to: directory.appendingPathComponent("manifest.json"), options: .atomic)
    }
}
