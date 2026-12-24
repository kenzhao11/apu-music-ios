import SwiftUI

/// build36: iOS 26 真机上 SwiftUI `List` 仍会铺一层不透明底色，把页面的封面流动
/// 背景盖成纯黑（`scrollContentBackground(.hidden)` 在模拟器有效、真机无效）。
/// 资料库/已下载/喜欢/设置等页面统一改成 ScrollView + 半透明玻璃卡片行：
/// 背景直接画在页面根视图上，与首页/歌单详情同一套（真机已确认彩色）。
struct AmbientCard<Content: View>: View {
    private let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        VStack(spacing: 0) { content() }
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(AppleTokens.Glass.background)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(AppleTokens.Glass.border, lineWidth: 0.5)
            }
    }
}

struct AmbientRowDivider: View {
    var leading: CGFloat = 52

    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.10))
            .frame(height: 0.5)
            .padding(.leading, leading)
    }
}

/// 玻璃卡片里的一行：图标 + 标题 + 可选右侧数值 + 箭头，整行可点。
struct AmbientNavRow: View {
    var icon: String
    var title: String
    var detail: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .regular))
                .frame(width: 26)
            Text(title).font(.system(size: 16))
            Spacer(minLength: 8)
            if let detail {
                Text(detail).font(.system(size: 13)).foregroundStyle(AppleTokens.Text.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppleTokens.Text.tertiary)
        }
        .foregroundStyle(AppleTokens.Text.primary)
        .frame(minHeight: 50)
        .padding(.horizontal, 16)
        .contentShape(Rectangle())
    }
}

struct AmbientSectionHeader: View {
    var title: String

    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(AppleTokens.Text.secondary)
            .padding(.horizontal, 30)
    }
}

/// ScrollView 列表没有 List 的 EditButton 行为，用简单编辑开关配合行内删除按钮。
struct AmbientEditToggleLabel: View {
    var editing: Bool

    var body: some View {
        Text(editing ? "完成" : "编辑").font(.system(size: 15, weight: .medium))
    }
}
