import Foundation

struct PluginScanner: Sendable {
    let roots: [PluginSource: URL]

    init(roots: [PluginSource: URL]? = nil) {
        self.roots = roots ?? Dictionary(uniqueKeysWithValues: PluginSource.allCases.map { ($0, $0.rootURL) })
    }

    func scan() async -> ScanSnapshot {
        await withTaskGroup(of: ScanSnapshot.self, returning: ScanSnapshot.self) { group in
            for source in PluginSource.allCases {
                guard let root = roots[source] else { continue }
                for type in PluginType.allCases {
                    let directory = root.appendingPathComponent(type.folderName, isDirectory: true)
                    group.addTask {
                        Self.scanType(directory: directory, source: source, type: type)
                    }
                }
            }

            var snapshot = ScanSnapshot.empty
            for await part in group {
                if Task.isCancelled { break }
                snapshot.plugins.append(contentsOf: part.plugins)
                snapshot.entries.append(contentsOf: part.entries)
                snapshot.warnings.append(contentsOf: part.warnings)
            }
            return Self.merged(snapshot)
        }
    }

    private static func scanType(directory: URL, source: PluginSource, type: PluginType) -> ScanSnapshot {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.path) else { return .empty }
        // 类型目录下的一级文件夹即一款插件
        let pluginDirectories = childDirectories(of: directory, fileManager: fm)
        var snapshot = ScanSnapshot.empty
        var buckets: [String: EntryBucket] = [:]

        for pluginDirectory in pluginDirectories {
            if Task.isCancelled { break }
            if TextRules.isProtectedFolder(pluginDirectory.lastPathComponent) { continue }
            let pluginName = TextRules.displayBase(pluginDirectory.lastPathComponent)

            addEntry(
                kind: .plugin,
                original: pluginName,
                occurrence: TranslationOccurrence(
                    path: pluginDirectory.path, pluginPath: pluginDirectory.path, source: source, type: type,
                    categoryName: type.title
                ),
                buckets: &buckets
            )

            scanTemplates(
                in: pluginDirectory,
                pluginRoot: pluginDirectory,
                pluginName: pluginName,
                group: nil,
                source: source,
                type: type,
                snapshot: &snapshot,
                buckets: &buckets
            )
        }
        snapshot.entries = buckets.values.map(\.entry)
        return snapshot
    }

    private static func scanTemplates(
        in directory: URL,
        pluginRoot: URL,
        pluginName: String,
        group: URL?,
        source: PluginSource,
        type: PluginType,
        snapshot: inout ScanSnapshot,
        buckets: inout [String: EntryBucket]
    ) {
        if Task.isCancelled { return }
        let fm = FileManager.default
        let templateFiles = TemplateEngine.directTemplateFiles(in: directory, fileManager: fm)
        if !templateFiles.isEmpty {
            let isFxFactory = TextRules.isFxFactoryDirectory(directory, fileManager: fm)
                || group.map { TextRules.isFxFactoryDirectory($0, fileManager: fm) } == true
            let record = PluginRecord(
                path: directory.path,
                name: directory.lastPathComponent,
                pluginPath: pluginRoot.path,
                pluginName: pluginName,
                source: source,
                type: type,
                categoryName: type.title,
                groupPath: group?.path,
                templateFiles: templateFiles.map(\.path),
                isFxFactory: isFxFactory
            )
            snapshot.plugins.append(record)

            // 插件根目录本身就是模板时，插件名已经代表它，不再重复生成模板词条。
            if directory != pluginRoot {
                addEntry(
                    kind: .template,
                    original: TextRules.displayBase(directory.lastPathComponent),
                    occurrence: TranslationOccurrence(
                        path: directory.path, pluginPath: pluginRoot.path, source: source, type: type,
                        categoryName: type.title
                    ),
                    buckets: &buckets
                )
            }

            if let group,
               !TextRules.isProtectedFolder(group.lastPathComponent),
               !TextRules.isFxFactoryDirectory(group, fileManager: fm) {
                addEntry(
                    kind: .group,
                    original: TextRules.displayBase(group.lastPathComponent),
                    occurrence: TranslationOccurrence(
                        path: group.path, pluginPath: pluginRoot.path, source: source, type: type,
                        categoryName: type.title
                    ),
                    buckets: &buckets
                )
            }

            for file in templateFiles {
                do {
                    let text = try TemplateEngine.read(file)
                    for name in TemplateEngine.parameterNames(in: text) {
                        addEntry(
                            kind: .parameter,
                            original: name,
                            occurrence: TranslationOccurrence(
                                path: file.path, pluginPath: pluginRoot.path, source: source, type: type,
                                categoryName: type.title
                            ),
                            buckets: &buckets
                        )
                    }
                } catch {
                    if snapshot.warnings.count < 100 {
                        snapshot.warnings.append("\(file.lastPathComponent)：\(error.localizedDescription)")
                    }
                }
            }
            return
        }

        for child in childDirectories(of: directory, fileManager: fm) {
            let name = child.lastPathComponent
            if TextRules.isProtectedFolder(name) { continue }
            let childGroup: URL?
            if directory == pluginRoot && group == nil
                && TemplateEngine.directTemplateFiles(in: child, fileManager: fm).isEmpty {
                childGroup = child
            } else {
                childGroup = group
            }
            scanTemplates(
                in: child,
                pluginRoot: pluginRoot,
                pluginName: pluginName,
                group: childGroup,
                source: source,
                type: type,
                snapshot: &snapshot,
                buckets: &buckets
            )
        }
    }

    private static func childDirectories(of directory: URL, fileManager: FileManager) -> [URL] {
        let urls = (try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return urls.filter { url in
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return false }
            return values.isDirectory == true && values.isSymbolicLink != true
        }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private static func addEntry(
        kind: EntryKind,
        original: String,
        occurrence: TranslationOccurrence,
        buckets: inout [String: EntryBucket]
    ) {
        let key = TextRules.makeKey(kind: kind, original: original)
        if var bucket = buckets[key] {
            if bucket.paths.insert(occurrence.path).inserted {
                bucket.entry.occurrences.append(occurrence)
            }
            buckets[key] = bucket
        } else {
            buckets[key] = EntryBucket(entry: TranslationEntry(kind: kind, original: original, occurrence: occurrence))
        }
    }

    private static func merged(_ snapshot: ScanSnapshot) -> ScanSnapshot {
        var buckets: [String: EntryBucket] = [:]
        for entry in snapshot.entries {
            for occurrence in entry.occurrences {
                if var bucket = buckets[entry.id] {
                    if bucket.paths.insert(occurrence.path).inserted {
                        bucket.entry.occurrences.append(occurrence)
                    }
                    buckets[entry.id] = bucket
                } else {
                    var newEntry = entry
                    newEntry.occurrences = [occurrence]
                    buckets[entry.id] = EntryBucket(entry: newEntry)
                }
            }
        }
        let entries = buckets.values.map(\.entry).sorted {
            if $0.kind.rawValue != $1.kind.rawValue {
                return EntryKind.allCases.firstIndex(of: $0.kind)! < EntryKind.allCases.firstIndex(of: $1.kind)!
            }
            return $0.original.localizedStandardCompare($1.original) == .orderedAscending
        }
        return ScanSnapshot(
            plugins: snapshot.plugins.sorted { $0.path < $1.path },
            entries: entries,
            warnings: snapshot.warnings
        )
    }
}

private struct EntryBucket {
    var entry: TranslationEntry
    var paths: Set<String>

    init(entry: TranslationEntry) {
        self.entry = entry
        self.paths = Set(entry.occurrences.map(\.path))
    }
}
