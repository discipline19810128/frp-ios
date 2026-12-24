import SwiftUI

struct ProxyRuleEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var rule: ProxyRule
    let isNew: Bool
    let onSave: (ProxyRule) -> Void

    init(rule: ProxyRule, isNew: Bool, onSave: @escaping (ProxyRule) -> Void) {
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
                    ForEach(ProxyRule.RuleType.allCases) { type in
                        Text(type.rawValue).tag(type)
                    }
                }
                TextField("localIP", text: $rule.localIP)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("localPort", value: $rule.localPort, format: .number)
                    .keyboardType(.numberPad)
                if rule.type == .tcp || rule.type == .udp {
                    TextField("remotePort（frps 上暴露的端口）", value: $rule.remotePort, format: .number)
                        .keyboardType(.numberPad)
                }
            }

            if rule.type == .http || rule.type == .https {
                Section("HTTP/HTTPS 路由") {
                    TextField("customDomains（逗号分隔）", text: $rule.customDomainsText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("subdomain", text: $rule.subdomain)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }

            Section {
                Text(rule.explanation)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(isNew ? "新建代理规则" : "编辑代理规则")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    onSave(rule)
                    dismiss()
                }
                .disabled(rule.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}
