import SwiftUI
import UniformTypeIdentifiers

/// 媒体源管理：已连接的 WebDAV / NAS / 系统文件夹、扫描入口与添加连接表单。
struct MediaSourcesView: View {
    @StateObject private var hub = MediaHub.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if hub.connections.isEmpty {
                        Text("还没有连接任何媒体源")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(hub.connections) { connection in
                            connectionRow(connection)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        hub.remove(connection)
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                }
                        }
                    }
                } header: {
                    Text("已连接")
                } footer: {
                    Text("凭据保存在系统 Keychain。WebDAV 支持群晖、威联通、TrueNAS、Nextcloud、坚果云与 AList。")
                }

                Section {
                    Button {
                        Task { await hub.scanAll(force: true) }
                    } label: {
                        HStack(spacing: 10) {
                            if hub.isScanning { ProgressView() }
                            Label {
                                Text(hub.isScanning ? "正在扫描…" : "扫描全部媒体源")
                            } icon: {
                                Image(systemName: "arrow.triangle.2.circlepath")
                            }
                        }
                    }
                    .disabled(hub.isScanning || hub.isDemoMode)

                    NavigationLink {
                        MediaConnectionEditor()
                    } label: {
                        Label("添加网盘 / NAS", systemImage: "plus.circle")
                    }
                } footer: {
                    Text("新连接会自动扫描一次；App 启动时也会在后台刷新 30 分钟内未更新过的媒体源。")
                }

                if hub.isScanning || !hub.scanStatus.isEmpty || !hub.metadataStatus.isEmpty {
                    Section("扫描状态") {
                        VStack(alignment: .leading, spacing: 8) {
                            if !hub.scanStatus.isEmpty {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text(hub.scanStatus).font(.footnote)
                                }
                            }
                            if !hub.metadataStatus.isEmpty {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text(hub.metadataStatus).font(.footnote)
                                }
                            }
                        }
                    }
                }

                Section("支持范围") {
                    VStack(alignment: .leading, spacing: 8) {
                        supportLine("externaldrive.connected.to.line.below", "NAS 与 WebDAV 网盘：群晖、威联通、TrueNAS、Nextcloud、坚果云直接添加。")
                        supportLine("cloud", "百度网盘、阿里云盘、夸克网盘、115：先在 AList 中挂载，再添加 AList 的 WebDAV 地址。")
                        supportLine("folder", "iCloud Drive、OneDrive、Google Drive，以及「文件」App 中已连接的 SMB 网络位置：用系统文件夹添加。")
                        supportLine("play.rectangle", "扫描只会读取文件列表，不会上传或修改你的文件。")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("媒体源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func connectionRow(_ connection: MediaConnection) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: connection.kind.systemImage)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.tint)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(connection.name)
                        .font(.system(size: 15, weight: .semibold))
                    Text(connection.displayLocation)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(connection.kind.title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
            }

            HStack(spacing: 12) {
                countText(.video, connection)
                countText(.audio, connection)
                countText(.image, connection)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if let last = connection.lastScanAt {
                Text("上次扫描 \(Self.dateText(last))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            if let error = connection.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
    }

    private func countText(_ kind: MediaKind, _ connection: MediaConnection) -> some View {
        Text("\(kind.title) \(hub.count(for: connection, kind: kind))")
    }

    private func supportLine(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .frame(width: 16)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}

/// 添加 WebDAV 或系统文件夹连接。
struct MediaConnectionEditor: View {
    @StateObject private var hub = MediaHub.shared
    @Environment(\.dismiss) private var dismiss

    @State private var kind: MediaConnectionKind = .webdav
    @State private var presetID = ProcessInfo.processInfo.arguments.contains("-demoAddSource") ? "synology" : "custom"
    @State private var name = ""
    @State private var url = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var message: String?
    @State private var errorMessage: String?
    @State private var showFolderImporter = false

    private var selectedPreset: MediaSourcePreset {
        MediaSourcePreset.all.first { $0.id == presetID } ?? MediaSourcePreset.all[0]
    }

    var body: some View {
        Form {
            Section("类型") {
                Picker("添加方式", selection: $kind) {
                    ForEach(MediaConnectionKind.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
            }

            if kind == .webdav {
                webdavForm
            } else {
                folderForm
            }

            if let message {
                Section {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("添加媒体源")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if name.isEmpty, url.isEmpty, presetID != "custom" {
                applyPreset(presetID)
            }
        }
        .onChange(of: presetID) { _, newValue in
            applyPreset(newValue)
        }
        .fileImporter(
            isPresented: $showFolderImporter,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            handleFolder(result)
        }
    }

    @ViewBuilder
    private var webdavForm: some View {
        Section("服务预设") {
            Picker("预设", selection: $presetID) {
                ForEach(MediaSourcePreset.all) { preset in
                    Text(preset.name).tag(preset.id)
                }
            }
            Text(selectedPreset.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        Section("连接信息") {
            TextField("名称", text: $name)
                .textInputAutocapitalization(.never)
            TextField("WebDAV 地址", text: $url)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TextField("用户名", text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("密码 / 应用密码", text: $password)
        }

        Section {
            Button {
                Task { await testAndAdd() }
            } label: {
                HStack(spacing: 8) {
                    if isWorking { ProgressView() }
                    Text(isWorking ? "正在测试连接…" : "测试并添加")
                        .fontWeight(.semibold)
                }
            }
            .disabled(isWorking)
        } footer: {
            Text("先验证 WebDAV 列目录成功，再保存连接并开始扫描。建议使用 HTTPS；局域网自建服务可使用 HTTP。")
        }
    }

    @ViewBuilder
    private var folderForm: some View {
        Section {
            Text("通过系统「文件」选择器添加文件夹。可访问 iCloud Drive、OneDrive、Google Drive，以及在「文件」App 里连接过的 SMB 共享（NAS / Windows / Mac）。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                message = nil
                errorMessage = nil
                showFolderImporter = true
            } label: {
                Label("选择文件夹…", systemImage: "folder.badge.plus")
            }
        } footer: {
            Text("首次选择后系统会请求访问权限，App 只读取其中的媒体文件列表。")
        }
    }

    private func applyPreset(_ id: String) {
        guard let preset = MediaSourcePreset.all.first(where: { $0.id == id }), id != "custom" else { return }
        name = preset.nameHint
        url = preset.urlHint
    }

    private func testAndAdd() async {
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else {
            errorMessage = "请填写 WebDAV 地址"
            return
        }
        guard URL(string: trimmedURL) != nil else {
            errorMessage = "WebDAV 地址格式不正确"
            return
        }

        isWorking = true
        errorMessage = nil
        message = "正在连接服务器…"

        var connection = MediaConnection(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? selectedPreset.nameHint
                : name.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: .webdav,
            baseURL: trimmedURL,
            username: username
        )
        connection.autoScan = true

        MediaCredentialStore.save(username: username, password: password, for: connection.id)
        do {
            let client = try WebDAVClient(connection: connection)
            _ = try await client.testConnection()
            hub.add(connection)
            isWorking = false
            message = nil
            dismiss()
        } catch {
            MediaCredentialStore.delete(for: connection.id)
            errorMessage = error.localizedDescription
            message = nil
            isWorking = false
        }
    }

    private func handleFolder(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            let bookmark = try MediaFolderAccess.bookmark(for: url)
            var connection = MediaConnection(name: url.lastPathComponent, kind: .folder)
            connection.bookmark = bookmark
            connection.localPathHint = url.path
            connection.autoScan = true
            hub.add(connection)
            dismiss()
        } catch {
            errorMessage = "无法保存文件夹访问权限：\(error.localizedDescription)"
        }
    }
}
