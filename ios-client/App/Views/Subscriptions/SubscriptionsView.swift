import FlyxMeshKit
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct SubscriptionsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var expandedFeedID: String?
    @State private var adding = false
    @State private var address = ""
    @State private var format: SubscriptionFormat?
    @State private var sheet: Sheet?
    @State private var deleting: SubscriptionFeed?
    @State private var includeSecrets = false
    @State private var importingBackup = false
    @State private var exportingBackup = false
    @State private var document: FlyxJSONDocument?

    private enum Sheet: Identifiable {
        case offline, qr, nodeFilter(SubscriptionFeed)
        var id: String {
            switch self {
            case .offline: "offline"
            case .qr: "qr"
            case let .nodeFilter(feed): "filter.\(feed.id)"
            }
        }
    }

    var body: some View {
        FlyxPage {
            if store.config.feeds.isEmpty {
                quickSubscribe
            }
            if !store.config.feeds.isEmpty || store.config.profiles.contains(where: { $0.feed.isEmpty }) {
                HStack {
                    Text("订阅来源").font(.subheadline.weight(.semibold))
                    Spacer()
                    if store.config.feeds.isEmpty {
                        Text("同一时间仅启用一个").font(.caption).foregroundStyle(FlyxTheme.textMuted)
                    } else {
                        Button(adding ? "收起" : "添加订阅", systemImage: adding ? "chevron.up" : "plus") {
                            adding.toggle()
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(FlyxTheme.accent)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("subscriptions.add")
                    }
                }
                .padding(.horizontal, 4)
                if adding && !store.config.feeds.isEmpty { quickSubscribe }
                sources
            }
            if store.config.feeds.isEmpty {
                FlyxCard {
                    FlyxEmpty(title: "暂无订阅", message: "添加链接，或从文件导入已有订阅。", icon: "tray")
                }
            }
            maintenance
        }
        .navigationTitle("订阅")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("离线导入", systemImage: "square.and.arrow.down") { sheet = .offline }
                    .accessibilityIdentifier("subscriptions.offline")
            }
        }
        .onChange(of: store.incomingSubscription, initial: true) {
            if let url = store.incomingSubscription {
                adding = true
                address = url
                format = nil
                store.incomingSubscription = nil
            }
        }
        .sheet(item: $sheet) { item in
            switch item {
            case .offline: OfflineImportSheet()
            case let .nodeFilter(feed): FeedNodeFilterSheet(feed: feed)
            case .qr:
                QRScannerSheet(title: "扫描订阅二维码") { value in
                    guard let url = FlyxFormat.webURL(value) else { return "二维码中没有有效的 HTTP 或 HTTPS 订阅地址。" }
                    address = url.absoluteString
                    return nil
                }
            }
        }
        .fileImporter(isPresented: $importingBackup, allowedContentTypes: [.json]) { result in
            do { try store.restoreBackup(FlyxFormat.readFile(result.get())) }
            catch { store.report(error, title: "导入备份失败") }
        }
        .fileExporter(isPresented: $exportingBackup, document: document, contentType: .json,
                      defaultFilename: "flyxmesh-backup") { result in
            if case let .failure(error) = result { store.report(error, title: "导出备份失败") }
            document = nil
        }
        .confirmationDialog("删除订阅", isPresented: Binding(get: { deleting != nil }, set: {
            if !$0 { deleting = nil }
        }), titleVisibility: .visible, presenting: deleting) { feed in
            Button("删除订阅及节点", role: .destructive) { store.deleteFeed(feed); deleting = nil }
            Button("取消", role: .cancel) {}
        } message: { feed in
            Text("删除「\(feed.name)」及其节点？")
        }
        .accessibilityIdentifier("subscriptions")
    }

    private var quickSubscribe: some View {
        FlyxCard {
            FlyxSectionTitle("快速订阅")
            HStack(spacing: 6) {
                TextField("https:// 订阅地址", text: $address)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.subheadline, design: .monospaced))
                    .flyxInputSurface()
                    .accessibilityLabel("订阅地址")
                    .accessibilityIdentifier("subscriptions.url")
                    .onSubmit(pull)
                Button { address = UIPasteboard.general.string ?? "" } label: {
                    Image(systemName: "clipboard").frame(width: 38, height: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("粘贴订阅地址")
                .accessibilityIdentifier("subscriptions.paste")
                Button { sheet = .qr } label: {
                    Image(systemName: "qrcode.viewfinder").frame(width: 38, height: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("扫描订阅二维码")
                .accessibilityIdentifier("subscriptions.scanQR")
            }
            HStack {
                Text("订阅格式").font(.subheadline).foregroundStyle(FlyxTheme.textMuted)
                Spacer()
                FormatPicker(value: $format).labelsHidden().pickerStyle(.menu)
                    .accessibilityIdentifier("subscriptions.format")
            }
            Button(action: pull) {
                if store.isPulling {
                    HStack {
                        ProgressView().tint(FlyxTheme.onAccent).controlSize(.small)
                        Text("正在拉取")
                    }
                } else { Label("拉取订阅", systemImage: "arrow.down.to.line") }
            }
            .buttonStyle(FlyxPrimaryButtonStyle())
            .disabled(store.isPulling || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("subscriptions.pull")
        }
    }

    private var sources: some View {
        let counts = store.config.profiles.reduce(into: [String: Int]()) { counts, node in
            counts[node.feed, default: 0] += 1
        }
        return FlyxCard(spacing: 0, padding: 0) {
            Button { store.activateFeed(nil) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .foregroundStyle(FlyxTheme.accent)
                    Text("手动节点").font(.subheadline.weight(.semibold))
                    Spacer()
                    activationBadge(store.config.activeFeedID == nil)
                }
                .frame(minHeight: 48)
                .padding(.horizontal, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(store.config.activeFeedID == nil ? .isSelected : [])
            .accessibilityIdentifier("subscriptions.activate.manual")
            ForEach(store.config.feeds) { feed in
                Divider().padding(.horizontal, 14)
                feedRow(feed, count: counts[feed.id, default: 0])
            }
        }
    }

    private func activationBadge(_ active: Bool) -> some View {
        FlyxBadge(title: active ? "使用中" : "启用", tone: FlyxTheme.accent,
                  symbol: active ? "checkmark.circle.fill" : "circle")
    }

    private func feedRow(_ feed: SubscriptionFeed, count: Int) -> some View {
        let active = store.config.activeFeedID == feed.id
        let expanded = expandedFeedID == feed.id
        let syncing = store.syncing.contains(feed.id)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                : AnyLayout(HStackLayout(spacing: 4))
        return VStack(alignment: .leading, spacing: 6) {
            layout {
                Button {
                    expandedFeedID = expanded ? nil : feed.id
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(feed.name).font(.subheadline.weight(.semibold))
                                .lineLimit(expanded || typeSize.isAccessibilitySize ? nil : 2)
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.semibold)).foregroundStyle(FlyxTheme.textMuted)
                        }
                        feedSummary(feed, count: count)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(expanded ? "收起订阅详情" : "展开订阅详情、自动同步和节点过滤")
                .accessibilityIdentifier("subscriptions.details.\(feed.id)")
                HStack(spacing: 2) {
                    if feed.url != nil {
                        Button {
                            Task { await store.sync(feed) }
                        } label: {
                            Group {
                                if syncing {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                }
                            }
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                        }
                        .disabled(syncing)
                        .accessibilityLabel(syncing ? "正在同步\(feed.name)" : "同步\(feed.name)")
                        .accessibilityIdentifier("subscriptions.sync.\(feed.id)")
                    }
                    Button {
                        if active { store.showNodes() } else { store.activateFeed(feed) }
                    } label: {
                        activationBadge(active)
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(active ? "\(feed.name)使用中" : "启用\(feed.name)")
                    .accessibilityHint(active ? "查看节点" : "切换当前使用的订阅")
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityIdentifier("subscriptions.activate.\(feed.id)")
                }
            }
            QuotaDetails(meta: feed.meta, compact: true)
            if let error = feed.syncError {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(FlyxTheme.bad)
                    .lineLimit(expanded ? nil : 2)
            }
            if expanded {
                feedDetails(feed, active: active)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .accessibilityIdentifier("subscriptions.feed.\(feed.id)")
    }

    private func feedSummary(_ feed: SubscriptionFeed, count: Int) -> some View {
        HStack(spacing: 5) {
            Text("\(count) 个节点")
            if let date = feed.syncedAt {
                Text("·")
                if Calendar.current.isDateInToday(date) {
                    Text(date, format: .dateTime.hour().minute())
                } else {
                    Text(date, format: .dateTime.month(.defaultDigits).day())
                }
            } else if feed.url != nil {
                Text("· 等待同步")
            }
            if let changes = feed.syncNodeChanges {
                Text("·")
                Text("+\(changes.added.count) / −\(changes.removed.count)")
                    .foregroundStyle(FlyxTheme.accent)
            } else {
                Text("· \(feed.displayKind)")
            }
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(FlyxTheme.textMuted)
    }

    private func feedDetails(_ feed: SubscriptionFeed, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            if let date = feed.syncedAt {
                Text("\(feed.displayKind) · \(feed.url == nil ? "导入于" : "同步于") \(date.formatted(date: .abbreviated, time: .shortened))")
            }
            if let changes = feed.syncNodeChanges {
                DisclosureGroup("查看节点变化（+\(changes.added.count) / -\(changes.removed.count)）") {
                    if !changes.added.isEmpty {
                        Text("新增\n" + changes.added.joined(separator: "\n"))
                    }
                    if !changes.removed.isEmpty {
                        Text("移除\n" + changes.removed.joined(separator: "\n"))
                    }
                }
                .font(.footnote)
            }
            if let summary = feed.syncSummary {
                Text("上次保存 · \(summary)")
            }
            Text("运行状态 · \(applicationStatus(feed, active: active))")
            if feed.url != nil {
                Toggle("自动同步", isOn: Binding(get: {
                    store.config.feeds.first(where: { $0.id == feed.id })?.autoSync ?? feed.autoSync
                }, set: { store.setAutoSync($0, feed: feed) }))
                .font(.subheadline)
                .foregroundStyle(FlyxTheme.textPrimary)
                .accessibilityIdentifier("subscriptions.autoSync.\(feed.id)")
            }
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
                                                      : AnyLayout(HStackLayout())
            layout {
                feedActions(feed, active: active)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(FlyxTheme.accent)
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(FlyxTheme.textMuted)
    }

    @ViewBuilder private func feedActions(_ feed: SubscriptionFeed, active: Bool) -> some View {
        Button {
            sheet = .nodeFilter(feed)
        } label: {
            Label(feed.excludeKeywords.isEmpty ? "节点过滤" : "已过滤 \(store.config.excludedNodeNames(in: feed).count) 个节点", systemImage: "line.3.horizontal.decrease")
        }
        .accessibilityIdentifier("subscriptions.nodeFilter.\(feed.id)")
        if active {
            Button("查看节点") { store.showNodes() }
                .accessibilityIdentifier("subscriptions.viewNodes.\(feed.id)")
        }
        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
        Button(role: .destructive) { deleting = feed } label: {
            Label("删除订阅", systemImage: "trash")
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .foregroundStyle(FlyxTheme.bad)
    }

    private func applicationStatus(_ feed: SubscriptionFeed, active: Bool) -> String {
        guard active else { return "订阅未启用" }
        let snapshot = store.tunnel.connectionStatus
        if snapshot.state == .starting { return "等待内核启动" }
        if snapshot.state == .failed { return "内核运行异常" }
        guard snapshot.state == .running else { return "启动代理后应用" }
        let requiredFormat: SubscriptionFormat? = switch store.config.engine {
        case .mihomo: .clash
        case .singbox: .singbox
        case .https, .xray: nil
        }
        if store.config.mode != .direct, let requiredFormat,
           !store.hasSubscriptionConfig(feedID: feed.id, format: requiredFormat) {
            return "当前内核没有此订阅配置"
        }
        if snapshot.activeFeedID == feed.id, snapshot.engine == store.config.engine, snapshot.mode == store.config.mode,
           let syncedAt = feed.syncedAt, snapshot.activeFeedSyncedAt == syncedAt {
            return snapshot.mode == .direct ? "当前为直连模式" : "已应用到运行中的内核"
        }
        return snapshot.lastError == nil ? "等待内核确认" : "内核更新未确认"
    }

    private var maintenance: some View {
        FlyxCard {
            FlyxSectionTitle("备份与维护")
            Toggle("包含凭据（完整迁移）", isOn: $includeSecrets)
                .font(.subheadline)
                .accessibilityIdentifier("subscriptions.includeCredentials")
            if includeSecrets {
                Label("备份会明文保存节点凭据和订阅链接，请妥善保管。", systemImage: "lock.trianglebadge.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(FlyxTheme.amber)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { backupButtons }
                VStack(alignment: .leading, spacing: 8) { backupButtons }
            }
            Divider().overlay(FlyxTheme.hairline)
            DelayTestPicker()
        }
    }

    @ViewBuilder private var backupButtons: some View {
        Button("导出配置备份", systemImage: "square.and.arrow.up") {
            do {
                document = FlyxJSONDocument(try store.backup(includeSecrets: includeSecrets))
                exportingBackup = true
            } catch { store.report(error, title: "创建备份失败") }
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("subscriptions.exportBackup")
        Button("导入配置备份", systemImage: "square.and.arrow.down") { importingBackup = true }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("subscriptions.importBackup")
    }

    private func pull() {
        guard !store.isPulling else { return }
        guard let url = FlyxFormat.webURL(address) else {
            store.report(FlyxMeshError.invalid("请输入完整的 HTTP 或 HTTPS 订阅地址。"), title: "订阅地址无效")
            return
        }
        let input = url.absoluteString
        let draft = address
        let selectedFormat = format
        Task {
            do {
                try await store.pullSubscription(input, format: selectedFormat)
                if address == draft {
                    address = ""
                    adding = false
                }
            } catch {
                if !(error is CancellationError) { store.report(error, title: "拉取订阅失败") }
            }
        }
    }
}

struct FeedNodeFilterSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var input: String
    @State private var error: String?
    let feed: SubscriptionFeed

    init(feed: SubscriptionFeed) {
        self.feed = feed
        _input = State(initialValue: feed.excludeKeywords.joined(separator: "\n"))
    }

    private var keywords: [String] { input.split(whereSeparator: \.isNewline).map(String.init) }

    var body: some View {
        NavigationStack {
            Form {
                Section(feed.name) {
                    TextEditor(text: $input)
                        .font(.system(.subheadline, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(minHeight: 130)
                        .accessibilityLabel("排除关键词")
                    Button("流量 / 到期 / 官网 / 重置", systemImage: "plus.circle") {
                        let current = keywords
                        input = (current + NodeExclusionMatcher.preset.filter { !current.contains($0) }).joined(separator: "\n")
                    }
                    .buttonStyle(.bordered)
                    Button("清空过滤条件") { input = ""; error = nil }
                        .disabled(input.isEmpty)
                }
                Section {
                    Text("每行一个关键词，匹配节点名称且忽略大小写。可使用 /正则表达式/。")
                        .foregroundStyle(.secondary)
                    if let error { Text(error).foregroundStyle(FlyxTheme.bad) }
                }
            }
            .navigationTitle("节点过滤")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消", action: dismiss.callAsFunction) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        do { try store.setExcludeKeywords(keywords, feed: feed); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }
                }
            }
        }
    }
}

private struct DelayTestPicker: View {
    @Environment(AppStore.self) private var store
    @State private var draft = ""
    @State private var editing = false

    private var selection: DelayTestPreset {
        if editing { return .custom }
        if store.config.delayTestURL.isEmpty || store.config.delayTestURL == DelayTestPreset.gstatic.url?.absoluteString { return .gstatic }
        if store.config.delayTestURL == DelayTestPreset.cloudflare.url?.absoluteString { return .cloudflare }
        return .custom
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("延迟测试地址").font(.subheadline)
                Spacer()
                Picker("延迟测试地址", selection: Binding(get: { selection }, set: choose)) {
                    Text("gstatic 204").tag(DelayTestPreset.gstatic)
                    Text("Cloudflare 204").tag(DelayTestPreset.cloudflare)
                    Text("自定义").tag(DelayTestPreset.custom)
                }.labelsHidden().pickerStyle(.menu)
                .accessibilityIdentifier("subscriptions.delayPreset")
            }
            if selection == .custom {
                TextField("https:// 返回 204 的地址", text: $draft)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    .font(.system(.footnote, design: .monospaced))
                    .flyxInputSurface()
                    .accessibilityIdentifier("subscriptions.delayURL")
                    .onSubmit(save)
                Button("保存测速地址", action: save).font(.subheadline.weight(.medium))
            }
        }
        .onChange(of: store.config.delayTestURL, initial: true) {
            if !editing { draft = store.config.delayTestURL }
        }
    }

    private func choose(_ preset: DelayTestPreset) {
        editing = preset == .custom
        if let url = preset.url {
            do { try store.setDelayURL(url.absoluteString) }
            catch { store.report(error, title: "保存测速地址失败") }
        }
    }

    private func save() {
        do { try store.setDelayURL(draft); editing = false }
        catch { store.report(error, title: "保存测速地址失败") }
    }
}
