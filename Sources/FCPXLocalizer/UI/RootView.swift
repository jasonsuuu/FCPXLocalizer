import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: 224)
            Rectangle()
                .fill(AppTheme.divider)
                .frame(width: 1)
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(AppTheme.background)
        }
        .frame(minWidth: 1120, idealWidth: 1360, minHeight: 740, idealHeight: 860)
        .background(AppTheme.background)
        .preferredColorScheme(.light)
        .onAppear {
            if store.plugins.isEmpty && !store.isBusy { store.scan() }
        }
        .sheet(isPresented: $store.showSettings) {
            SettingsView(store: store)
        }
        .sheet(isPresented: $store.showApplyConfirmation) {
            ApplyConfirmSheet()
                .environmentObject(store)
        }
        .alert("操作提示", isPresented: errorPresented) {
            Button("好", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
        .alert(item: $store.operationToRestore) { operation in
            Alert(
                title: Text("还原这次操作？"),
                message: Text("将恢复 \(operation.summary)。此操作会撤销当时写入的参数与名称。"),
                primaryButton: .cancel(Text("取消")),
                secondaryButton: .default(Text("开始还原")) { store.restore(operation) }
            )
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch store.section {
        case .workspace: WorkspaceView()
        case .memory: MemoryView()
        case .backups: BackupView()
        }
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )
    }
}
