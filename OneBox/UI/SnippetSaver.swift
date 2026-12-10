import AppKit
import SwiftUI

struct SnippetSaveView: View {
    let content: String
    let groupNames: [String]

    @State private var title: String
    @State private var group: String
    @State private var newGroup = ""
    @State private var creatingGroup = false

    let onSave: (String, String) -> Void
    let onCancel: () -> Void

    init(
        content: String,
        groupNames: [String],
        onSave: @escaping (String, String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.content = content
        self.groupNames = groupNames
        self.onSave = onSave
        self.onCancel = onCancel
        _title = State(initialValue: Self.defaultTitle(from: content))
        _group = State(initialValue: groupNames.first ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("保存到常用语")
                .font(.system(size: 13, weight: .semibold))

            HStack(spacing: 8) {
                Text("标题")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, alignment: .leading)
                TextField("给这段内容起个名字", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
            }

            HStack(spacing: 8) {
                Text("分组")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, alignment: .leading)
                if creatingGroup {
                    TextField("新分组名称", text: $newGroup)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                    Button("取消") {
                        creatingGroup = false
                        newGroup = ""
                    }
                    .font(.system(size: 11))
                } else {
                    Picker("", selection: $group) {
                        Text("未分组").tag("")
                        ForEach(groupNames, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                    Button("新建分组") { creatingGroup = true }
                        .font(.system(size: 11))
                }
            }

            Text(content.count > 5000 ? "内容较长（\(content.count) 字），建议精简后再存" : "内容预览")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

            ScrollView {
                Text(content)
                    .font(.system(size: 12))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(10)
            }
            .frame(height: 180)
            .background(RoundedRectangle(cornerRadius: 8).fill(AppTheme.fieldFill))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(AppTheme.hairline, lineWidth: 1))

            HStack {
                Spacer()
                Button("取消") { onCancel() }
                    .keyboardShortcut(.cancelAction)
                Button("保存") {
                    let finalGroup = creatingGroup ? newGroup.trimmingCharacters(in: .whitespacesAndNewlines) : group
                    onSave(title.trimmingCharacters(in: .whitespacesAndNewlines), finalGroup)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 420)
    }

    static func defaultTitle(from content: String) -> String {
        let line = content
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? content
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count <= 20 ? trimmed : String(trimmed.prefix(20))
    }
}

/// 「服务」菜单入口：把任意 App 里选中的文字存成一条常用语。
@MainActor
final class SnippetSaver {
    private let viewModel: HistoryViewModel
    private var window: NSWindow?

    init(viewModel: HistoryViewModel) {
        self.viewModel = viewModel
    }

    func present(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let groups = Array(Set(viewModel.snippets.map {
            $0.groupName.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty })).sorted { $0.localizedStandardCompare($1) == .orderedAscending }

        let root = SnippetSaveView(
            content: trimmed,
            groupNames: groups,
            onSave: { [weak self] title, group in
                self?.viewModel.addSnippet(title: title, content: trimmed, group: group)
                self?.viewModel.loadSnippets()
                self?.window?.orderOut(nil)
            },
            onCancel: { [weak self] in
                self?.window?.orderOut(nil)
            }
        )

        if window == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 400),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "保存到常用语"
            window.isReleasedWhenClosed = false
            self.window = window
        }
        let hosting = NSHostingView(rootView: root)
        window?.contentView = hosting
        window?.setContentSize(hosting.fittingSize)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
