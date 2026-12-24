import SwiftUI

struct VisitorRuleEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var rule: VisitorRule
    let isNew: Bool
    let onSave: (VisitorRule) -> Void

    init(rule: VisitorRule, isNew: Bool, onSave: @escaping (VisitorRule) -> Void) {
        _rule = State(initialValue: rule)
        self.isNew = isNew
        self.onSave = onSave
    }

    var body: some View {
        Form {
            Section("基本") {
                TextField("名称（唯一）", text: $rule.name)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Picker("类型", selection: $rule.type) {
                    ForEach(VisitorRule.VisitorType.allCases) { type in
                        Text(type.rawValue).tag(type)
                    }
                }
                TextField("serverName（远端服务名）", text: $rule.serverName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("secretKey", text: $rule.secretKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section("本机监听") {
                TextField("bindAddr", text: $rule.bindAddr)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("bindPort", value: $rule.bindPort, format: .number)
                    .keyboardType(.numberPad)
            }

            Section {
                Text(rule.explanation)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(isNew ? "新建访问者规则" : "编辑访问者规则")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    onSave(rule)
                    dismiss()
                }
                .disabled(
                    rule.name.trimmingCharacters(in: .whitespaces).isEmpty ||
                    rule.serverName.trimmingCharacters(in: .whitespaces).isEmpty
                )
            }
        }
    }
}
