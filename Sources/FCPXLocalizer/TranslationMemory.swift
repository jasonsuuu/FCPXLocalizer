import Foundation

actor TranslationMemory {
    private let fileURL: URL
    private var records: [String: MemoryRecord]

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("FCPXLocalizer", isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            self.fileURL = directory.appendingPathComponent("translation-memory.json")
        }
        if let data = try? Data(contentsOf: self.fileURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            self.records = (try? decoder.decode([String: MemoryRecord].self, from: data)) ?? [:]
        } else {
            self.records = [:]
        }
    }

    func applyingMemory(to entries: [TranslationEntry]) -> [TranslationEntry] {
        // 词条类型调整后 id 会变化，再按原文兜底匹配一次，避免已有译文失效。
        var byOriginal: [String: MemoryRecord] = [:]
        for record in records.values {
            let key = record.original.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let existing = byOriginal[key] {
                if record.updatedAt > existing.updatedAt { byOriginal[key] = record }
            } else {
                byOriginal[key] = record
            }
        }

        return entries.map { entry in
            var copy = entry
            let key = entry.original.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let record = records[entry.id] ?? byOriginal[key] {
                copy.translated = record.translation
                copy.origin = record.origin == .manual ? .manual : .memory
            }
            return copy
        }
    }

    func remember(_ entries: [TranslationEntry]) {
        var changed = false
        for entry in entries where entry.isReady {
            let value = entry.cleanTranslation
            let record = MemoryRecord(
                id: entry.id,
                kind: entry.kind,
                original: entry.original,
                translation: value,
                updatedAt: Date(),
                origin: entry.origin
            )
            if records[entry.id]?.translation != value {
                records[entry.id] = record
                changed = true
            }
        }
        if changed { save() }
    }

    func all() -> [MemoryRecord] {
        records.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    func delete(ids: Set<String>) {
        let existing = records.keys.filter(ids.contains)
        guard !existing.isEmpty else { return }
        existing.forEach { records.removeValue(forKey: $0) }
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(records) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
