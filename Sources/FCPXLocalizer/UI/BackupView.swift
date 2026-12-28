import SwiftUI

struct BackupView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                PageHeader(title: "备份与还原", subtitle: "每一次写入都有独立快照，随时撤销完整操作")
                Spacer()
                Button { store.scan() } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(store.isBusy)
            }
            .padding(.top, 28)

            HStack(spacing: 10) {
                Image(systemName: "lock.shield")
                    .foregroundColor(AppTheme.green)
                Text("备份仅包含被修改的模板文件和重命名路径，不复制媒体素材，节省磁盘空间")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.secondaryText)
                Spacer()
            }
            .padding(14)
            .background(AppTheme.green.opacity(0.055))
            .clipShape(RoundedRectangle(cornerRadius: 12))

            if store.backupOperations.isEmpty {
                VStack {
                    EmptyState(
                        icon: "clock.arrow.circlepath",
                        title: "还没有汉化备份",
                        message: "第一次应用汉化时，会自动在这里创建可还原的操作记录。"
                    )
                }
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.divider))
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(store.backupOperations) { operation in
                            BackupCard(operation: operation)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 26)
    }
}

private struct BackupCard: View {
    @EnvironmentObject private var store: AppStore
    let operation: BackupOperation

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill((operation.restored ? AppTheme.tertiaryText : AppTheme.primary).opacity(0.09))
                    .frame(width: 46, height: 46)
                Image(systemName: operation.restored ? "checkmark.arrow.circlepath" : "externaldrive.badge.checkmark")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(operation.restored ? AppTheme.tertiaryText : AppTheme.primary)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(Self.dateFormatter.string(from: operation.date))
                        .font(.system(size: 14, weight: .semibold))
                    if operation.restored {
                        Text("已还原")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(AppTheme.secondaryText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.05))
                            .clipShape(Capsule())
                    }
                }
                Text(operation.summary)
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.secondaryText)
                Text("备份文件 \(operation.files.count) 个 · 重命名记录 \(operation.renames.count) 条")
                    .font(.system(size: 10))
                    .foregroundColor(AppTheme.tertiaryText)
            }
            Spacer()
            if !operation.restored {
                Button { store.operationToRestore = operation } label: {
                    Label("还原此次操作", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(store.isBusy)
            }
        }
        .padding(18)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.divider))
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter
    }()
}
