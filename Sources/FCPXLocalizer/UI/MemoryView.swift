import SwiftUI

struct MemoryView: View {
    @EnvironmentObject private var store: AppStore
    @State private var searchText = ""

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                PageHeader(title: "翻译记忆", subtitle: "已确认的译文会自动复用，不再重复请求 AI")
                Spacer()
                Button(role: .destructive) { store.deleteSelectedMemory() } label: {
                    Label("删除所选", systemImage: "trash")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(store.memorySelection.isEmpty)
            }
            .padding(.top, 28)

            HStack(spacing: 10) {
                Image(systemName: "bolt.horizontal.circle")
                    .foregroundColor(AppTheme.primary)
                Text("记忆按词条类型与原文智能匹配，跨插件共享相同译法")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.secondaryText)
                Spacer()
                Text("\(store.memoryRecords.count) 条")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
            }
            .padding(14)
            .background(AppTheme.primary.opacity(0.055))
            .clipShape(RoundedRectangle(cornerRadius: 12))

            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(AppTheme.tertiaryText)
                TextField("搜索记忆", text: $searchText)
                    .textFieldStyle(.plain)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(AppTheme.divider))

            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.divider))
                if filteredRecords.isEmpty {
                    EmptyState(
                        icon: "book.closed",
                        title: store.memoryRecords.isEmpty ? "翻译记忆还是空的" : "没有匹配的记忆",
                        message: store.memoryRecords.isEmpty ? "完成 AI 翻译或手动校对后，译文会自动保存在这里。" : "请尝试其他搜索关键词。"
                    )
                } else {
                    Table(filteredRecords, selection: $store.memorySelection) {
                        TableColumn("原文") { record in
                            Text(record.original)
                                .font(.system(size: 12, weight: .medium))
                        }
                        .width(min: 220, ideal: 300)
                        TableColumn("译文") { record in
                            Text(record.translation)
                                .font(.system(size: 12))
                                .foregroundColor(AppTheme.primary)
                        }
                        .width(min: 200, ideal: 280)
                        TableColumn("类型") { record in
                            KindBadge(kind: record.kind)
                        }
                        .width(min: 75, ideal: 85, max: 100)
                        TableColumn("更新时间") { record in
                            Text(Self.dateFormatter.string(from: record.updatedAt))
                                .font(.system(size: 11))
                                .foregroundColor(AppTheme.secondaryText)
                        }
                        .width(min: 130, ideal: 150)
                    }
                    .tableStyle(.inset)
                    .padding(7)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 26)
    }

    private var filteredRecords: [MemoryRecord] {
        guard !searchText.isEmpty else { return store.memoryRecords }
        return store.memoryRecords.filter {
            $0.original.localizedCaseInsensitiveContains(searchText)
                || $0.translation.localizedCaseInsensitiveContains(searchText)
        }
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()
}
