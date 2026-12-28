import SwiftUI

enum AppTheme {
    static let background = Color(red: 0.965, green: 0.968, blue: 0.978)
    static let card = Color.white
    static let primary = Color(red: 0.0, green: 0.478, blue: 1.0)
    static let secondaryText = Color(red: 0.43, green: 0.45, blue: 0.50)
    static let tertiaryText = Color(red: 0.60, green: 0.62, blue: 0.67)
    static let divider = Color.black.opacity(0.065)
    static let purple = Color(red: 0.48, green: 0.35, blue: 0.94)
    static let green = Color(red: 0.12, green: 0.68, blue: 0.42)
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(isEnabled ? AppTheme.primary : Color.gray.opacity(0.35))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(isEnabled ? .primary : AppTheme.tertiaryText)
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background(Color.white.opacity(configuration.isPressed ? 0.65 : 0.92))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.divider, lineWidth: 1))
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let detail: String
    let icon: String
    var tint: Color = AppTheme.primary

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(tint.opacity(0.10))
                    .frame(width: 40, height: 40)
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(tint)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(AppTheme.secondaryText)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(value)
                        .font(.system(size: 23, weight: .semibold, design: .rounded))
                        .foregroundColor(.primary)
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundColor(AppTheme.tertiaryText)
                }
            }
            Spacer()
        }
        .padding(16)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppTheme.divider, lineWidth: 1))
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let message: String
    var buttonTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(LinearGradient(
                        colors: [AppTheme.primary.opacity(0.13), AppTheme.purple.opacity(0.09)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                    .frame(width: 78, height: 78)
                Image(systemName: icon)
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(LinearGradient(
                        colors: [AppTheme.primary, AppTheme.purple],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
            }
            Text(title)
                .font(.system(size: 19, weight: .semibold))
            Text(message)
                .font(.system(size: 13))
                .foregroundColor(AppTheme.secondaryText)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .frame(maxWidth: 400)
            if let buttonTitle, let action {
                Button(buttonTitle, action: action)
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}

struct KindBadge: View {
    let kind: EntryKind

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: kind.icon)
                .font(.system(size: 10))
            Text(kind.shortTitle)
                .font(.system(size: 11, weight: .medium))
        }
        .foregroundColor(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.09))
        .clipShape(Capsule())
    }

    private var color: Color {
        switch kind {
        case .plugin: return AppTheme.primary
        case .group: return .orange
        case .template: return AppTheme.purple
        case .parameter: return AppTheme.green
        }
    }
}

struct PageHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 28, weight: .bold, design: .rounded))
            Text(subtitle)
                .font(.system(size: 13))
                .foregroundColor(AppTheme.secondaryText)
        }
    }
}
