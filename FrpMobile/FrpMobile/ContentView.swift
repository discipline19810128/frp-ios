import SwiftUI
import FrpCore

struct ContentView: View {
    @StateObject private var model = ClientViewModel()
    @State private var editingProxy: ProxyRule?
    @State private var editingProxyIsNew = false
    @State private var editingVisitor: VisitorRule?
    @State private var editingVisitorIsNew = false
    @State private var validationMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                serverSection
                proxySection
                visitorSection
                controlSection
                statusSection
                logSection
            }
            .navigationTitle("frpc")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("校验配置") {
                        let err = model.validateConfig()
                        validationMessage = err.isEmpty ? "配置有效" : err
                    }
                }
            }
            .alert("配置校验", isPresented: Binding(
                get: { validationMessage != nil },
                set: { if !$0 { validationMessage = nil } }
            )) {
                Button("好", role: .cancel) { validationMessage = nil }
            } message: {
                Text(validationMessage ?? "")
            }
            .sheet(item: $editingProxy) { rule in
                NavigationStack {
                    ProxyRuleEditorView(rule: rule, isNew: editingProxyIsNew) { saved in
                        if let idx = model.proxies.firstIndex(where: { $0.id == saved.id }) {
                            model.proxies[idx] = saved
                        } else {
                            model.proxies.append(saved)
                        }
                    }
                }
            }
            .sheet(item: $editingVisitor) { rule in
                NavigationStack {
                    VisitorRuleEditorView(rule: rule, isNew: editingVisitorIsNew) { saved in
                        if let idx = model.visitors.firstIndex(where: { $0.id == saved.id }) {
                            model.visitors[idx] = saved
                        } else {
                            model.visitors.append(saved)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Server

    private var serverSection: some View {
        Section {
            TextField("serverAddr（如 frps.example.com）", text: $model.serverAddr)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            TextField("serverPort", value: $model.serverPort, format: .number)
                .keyboardType(.numberPad)
            SecureField("token", text: $model.token)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Picker("传输协议", selection: $model.transportProtocol) {
                ForEach(TransportProtocol.allCases) { proto in
                    Text(proto.rawValue).tag(proto)
                }
            }
            Toggle("TLS", isOn: $model.tlsEnable)
            Picker("日志级别", selection: $model.logLevel) {
                ForEach(["trace", "debug", "info", "warn", "error"], id: \.self) { level in
                    Text(level).tag(level)
                }
            }
        } header: {
            Text("服务器")
        } footer: {
            Text("token 会保存在 UserDefaults 中，正式发布前建议改为 Keychain。")
        }
    }

    // MARK: - Proxies

    private var proxySection: some View {
        Section {
            if model.proxies.isEmpty {
                Text("暂无代理规则")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.proxies) { rule in
                Button {
                    editingProxyIsNew = false
                    editingProxy = rule
                } label: {
                    ruleRow(title: rule.name, badge: rule.type.rawValue, detail: rule.summary)
                }
                .buttonStyle(.plain)
            }
            .onDelete { offsets in
                model.proxies.remove(atOffsets: offsets)
            }
            Button {
                editingProxyIsNew = true
                editingProxy = ProxyRule(name: "proxy-\(model.proxies.count + 1)")
            } label: {
                Label("添加代理规则", systemImage: "plus.circle")
            }
        } header: {
            Text("代理规则 (proxies)")
        } footer: {
            Text("tcp/udp：frps 暴露 remotePort 并转发到本机 localPort；http/https：按域名转发到本机服务。")
        }
    }

    // MARK: - Visitors

    private var visitorSection: some View {
        Section {
            if model.visitors.isEmpty {
                Text("暂无访问者规则")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.visitors) { rule in
                Button {
                    editingVisitorIsNew = false
                    editingVisitor = rule
                } label: {
                    ruleRow(title: rule.name, badge: rule.type.rawValue, detail: rule.summary)
                }
                .buttonStyle(.plain)
            }
            .onDelete { offsets in
                model.visitors.remove(atOffsets: offsets)
            }
            Button {
                editingVisitorIsNew = true
                editingVisitor = VisitorRule(name: "visitor-\(model.visitors.count + 1)")
            } label: {
                Label("添加访问者规则", systemImage: "plus.circle")
            }
        } header: {
            Text("访问者规则 (visitors)")
        } footer: {
            Text("在 iPhone 本机 127.0.0.1:bindPort 监听，经 frps 访问远端 stcp/sudp/xtcp 服务；前台运行时有效。")
        }
    }

    private func ruleRow(title: String, badge: String, detail: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(badge.uppercased())
                .font(.caption2)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.accentColor.opacity(0.15))
                .clipShape(Capsule())
        }
        .contentShape(Rectangle())
    }

    // MARK: - Control

    private var controlSection: some View {
        Section("控制") {
            HStack(spacing: 12) {
                Button {
                    model.start()
                } label: {
                    Label("启动", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isRunning || model.status == FrpCoreStatusStopping || model.serverAddr.trimmingCharacters(in: .whitespaces).isEmpty)

                Button {
                    model.stop()
                } label: {
                    Label("停止", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!model.isRunning && model.status == FrpCoreStatusStopped)
            }
            Button {
                model.reload()
            } label: {
                Label("应用配置并重载", systemImage: "arrow.clockwise")
            }
            .disabled(!model.isRunning)

            if let err = model.errorMessage, !err.isEmpty {
                Text(err)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    // MARK: - Status

    private var statusSection: some View {
        Section("状态") {
            HStack {
                Circle()
                    .fill(statusColor)
                    .frame(width: 10, height: 10)
                Text(statusTitle)
                Spacer()
                Text("frp \(FrpCoreVersion())")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !model.lastError.isEmpty {
                Text(model.lastError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            ForEach(model.proxyStatuses) { item in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(item.name)
                            .font(.subheadline)
                        Text(item.type)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(item.status)
                            .font(.caption)
                            .foregroundStyle(item.status == "running" ? Color.green : Color.secondary)
                    }
                    if let err = item.err, !err.isEmpty {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    if let remote = item.remoteAddr, !remote.isEmpty {
                        Text("remote: \(remote)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var statusTitle: String {
        if model.status == FrpCoreStatusConnected {
            return "已连接"
        } else if model.status == FrpCoreStatusConnecting {
            return "连接中…"
        } else if model.status == FrpCoreStatusReconnecting {
            return "重连中…"
        } else if model.status == FrpCoreStatusStarting {
            return "启动中…"
        } else if model.status == FrpCoreStatusStopping {
            return "停止中…"
        } else if model.status == FrpCoreStatusError {
            return "出错"
        }
        return "已停止"
    }

    private var statusColor: Color {
        if model.status == FrpCoreStatusConnected {
            return .green
        } else if model.status == FrpCoreStatusError {
            return .red
        } else if model.status == FrpCoreStatusStopped {
            return .gray
        }
        return .orange
    }

    // MARK: - Logs

    private var logSection: some View {
        Section {
            LogView(lines: model.logs)
                .frame(minHeight: 180, maxHeight: 280)
        } header: {
            HStack {
                Text("日志")
                Spacer()
                Button("清空") {
                    model.clearLogs()
                }
                .font(.caption)
                .textCase(nil)
            }
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
