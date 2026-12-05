import SwiftUI

struct DiscoverView: View {
    @Environment(LUTStore.self) private var store
    @Environment(OnlineCatalogService.self) private var catalog

    @State private var selectedChannel: OnlineLUTChannel = .songying
    @State private var searchText = ""
    @State private var selectedCategory = "全部"
    @State private var selectedItem: OnlineLUTItem?
    @State private var showingAddFeedSheet = false
    @State private var newFeedName = ""
    @State private var newFeedURL = ""

    private var currentItems: [OnlineLUTItem] {
        switch selectedChannel {
        case .songying: return catalog.songyingItems
        case .lumixCommunity: return catalog.lumixItems
        case .customFeed: return catalog.customItems
        }
    }

    private var currentError: String? {
        switch selectedChannel {
        case .songying: return catalog.songyingError
        case .lumixCommunity: return catalog.lumixError
        case .customFeed: return catalog.customError
        }
    }

    private var isLoading: Bool {
        switch selectedChannel {
        case .songying: return catalog.isLoadingSongying
        case .lumixCommunity: return catalog.isLoadingLumix
        case .customFeed: return catalog.isLoadingCustom
        }
    }

    private var categories: [String] {
        let cats = Set(currentItems.map(\.category).filter { !$0.isEmpty })
        return ["全部"] + cats.sorted()
    }

    private var filteredItems: [OnlineLUTItem] {
        currentItems.filter { item in
            let matchCat = (selectedCategory == "全部" || item.category == selectedCategory)
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matchQuery = q.isEmpty ||
                item.title.lowercased().contains(q) ||
                item.author.lowercased().contains(q) ||
                item.baseProfile.lowercased().contains(q) ||
                item.category.lowercased().contains(q)
            return matchCat && matchQuery
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                Picker("频道", selection: $selectedChannel) {
                    ForEach(OnlineLUTChannel.allCases) { channel in
                        Text(channel.rawValue).tag(channel)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .onChange(of: selectedChannel) { _, _ in
                    selectedCategory = "全部"
                    Task { await loadCurrentChannelIfNeeded() }
                }

                if selectedChannel == .customFeed {
                    customFeedHeader
                }

                if categories.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(categories, id: \.self) { cat in
                                Button {
                                    selectedCategory = cat
                                } label: {
                                    Text(cat)
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(
                                            selectedCategory == cat ? Color.accentColor : Color.white.opacity(0.08),
                                            in: Capsule()
                                        )
                                        .foregroundStyle(selectedCategory == cat ? .white : .primary)
                                }
                            }
                        }
                        .padding(.horizontal)
                    }
                }

                Group {
                    if isLoading && currentItems.isEmpty {
                        Spacer()
                        ProgressView("正在加载在线 LUT 库…")
                        Spacer()
                    } else if let err = currentError, currentItems.isEmpty {
                        ContentUnavailableView {
                            Label("暂时无法获取在线列表", systemImage: "wifi.exclamationmark")
                        } description: {
                            Text(err)
                        } actions: {
                            Button("重新加载") {
                                Task { await refreshCurrentChannel() }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    } else if filteredItems.isEmpty {
                        ContentUnavailableView(
                            selectedChannel == .customFeed && store.customFeeds.isEmpty ? "尚未添加自定义 LUT 源" : "没有匹配的 LUT",
                            systemImage: "sparkles",
                            description: Text(selectedChannel == .customFeed && store.customFeeds.isEmpty
                                              ? "点击右上角 + 添加你的 GitHub JSON LUT 列表，长期稳定更新。"
                                              : "尝试更换搜索关键词或切换分类。")
                        )
                    } else {
                        ScrollView {
                            LazyVGrid(
                                columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                                spacing: 12
                            ) {
                                ForEach(filteredItems) { item in
                                    OnlineLUTCard(
                                        item: item,
                                        isInstalled: isInstalled(item),
                                        isDownloading: catalog.downloadingIDs.contains(item.id),
                                        onTapCard: { selectedItem = item },
                                        onDownload: {
                                            Task { await downloadItem(item, openStudio: false) }
                                        }
                                    )
                                }
                            }
                            .padding(.horizontal)
                            .padding(.bottom, 20)
                        }
                        .refreshable {
                            await refreshCurrentChannel()
                        }
                    }
                }
            }
            .navigationTitle("发现 LUT")
            .searchable(text: $searchText, prompt: "搜索 LUT 名称、作者或 V-Log")
            .toolbar {
                if selectedChannel == .customFeed {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showingAddFeedSheet = true
                        } label: {
                            Image(systemName: "plus")
                        }
                    }
                } else {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            Task { await refreshCurrentChannel() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
            .task {
                await loadCurrentChannelIfNeeded()
            }
            .sheet(item: $selectedItem) { item in
                OnlineLUTDetailSheet(
                    item: item,
                    isInstalled: isInstalled(item),
                    isDownloading: catalog.downloadingIDs.contains(item.id),
                    onDownload: {
                        Task { await downloadItem(item, openStudio: false) }
                    },
                    onCompareNow: {
                        Task {
                            await downloadItem(item, openStudio: true)
                            selectedItem = nil
                        }
                    }
                )
            }
            .sheet(isPresented: $showingAddFeedSheet) {
                addCustomFeedSheet
            }
        }
    }

    private var customFeedHeader: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.customFeeds) { feed in
                    HStack(spacing: 6) {
                        Text(feed.name)
                            .font(.caption.weight(.medium))
                        Button {
                            store.removeCustomFeed(feed)
                            Task { await catalog.fetchCustomFeeds(store.customFeeds) }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.08), in: Capsule())
                }
                Button {
                    showingAddFeedSheet = true
                } label: {
                    Label("添加 JSON 源", systemImage: "plus.circle")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.accentColor.opacity(0.2), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal)
        }
    }

    private var addCustomFeedSheet: some View {
        NavigationStack {
            Form {
                Section("数据源信息") {
                    TextField("名称（如：我的胶片库）", text: $newFeedName)
                    TextField("JSON 地址（https://...）", text: $newFeedURL)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }

                Section("JSON 格式说明") {
                    Text("""
支持返回 JSON 数组或包含 items 字段的对象，每条记录支持字段：
• title / name（名称，必填）
• author（作者）
• category（分类）
• baseProfile（如 V-Log / STD）
• previewUrl（样张图片 URL）
• downloadUrl（.cube / .vlt / .zip 直链）
""")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("添加自定义 LUT 源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showingAddFeedSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        store.addCustomFeed(name: newFeedName, urlString: newFeedURL)
                        newFeedName = ""
                        newFeedURL = ""
                        showingAddFeedSheet = false
                        Task { await catalog.fetchCustomFeeds(store.customFeeds) }
                    }
                    .disabled(newFeedURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func isInstalled(_ item: OnlineLUTItem) -> Bool {
        store.luts.contains { $0.sourceID == item.id }
    }

    private func loadCurrentChannelIfNeeded() async {
        switch selectedChannel {
        case .songying:
            if catalog.songyingItems.isEmpty { await catalog.fetchSongyingCatalog() }
        case .lumixCommunity:
            if catalog.lumixItems.isEmpty { await catalog.fetchLumixCommunity() }
        case .customFeed:
            if !store.customFeeds.isEmpty { await catalog.fetchCustomFeeds(store.customFeeds) }
        }
    }

    private func refreshCurrentChannel() async {
        switch selectedChannel {
        case .songying: await catalog.fetchSongyingCatalog()
        case .lumixCommunity: await catalog.fetchLumixCommunity()
        case .customFeed: await catalog.fetchCustomFeeds(store.customFeeds)
        }
    }

    private func downloadItem(_ item: OnlineLUTItem, openStudio: Bool) async {
        if let existing = store.luts.first(where: { $0.sourceID == item.id }) {
            if openStudio {
                store.assignAsLookLUT(existing)
            } else {
                store.showToast("「\(existing.name)」已在本地库中")
            }
            return
        }
        do {
            let installed = try await catalog.downloadAndInstall(item, into: store)
            if openStudio, let first = installed.first {
                store.assignAsLookLUT(first)
            }
        } catch {
            store.showToast("下载失败：\(error.localizedDescription)")
        }
    }
}

private struct OnlineLUTCard: View {
    let item: OnlineLUTItem
    let isInstalled: Bool
    let isDownloading: Bool
    let onTapCard: () -> Void
    let onDownload: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let url = item.previewURL {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let img):
                                img.resizable().scaledToFill()
                            case .failure:
                                placeholderPreview
                            case .empty:
                                placeholderPreview.overlay(ProgressView().controlSize(.small))
                            @unknown default:
                                placeholderPreview
                            }
                        }
                    } else {
                        placeholderPreview
                    }
                }
                .frame(height: 118)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                Text(item.baseProfile)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.65), in: Capsule())
                    .padding(6)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(item.author)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Button {
                onDownload()
            } label: {
                HStack(spacing: 4) {
                    if isDownloading {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: isInstalled ? "checkmark.circle.fill" : "arrow.down.circle")
                    }
                    Text(isDownloading ? "下载中" : (isInstalled ? "已安装" : "下载"))
                }
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .tint(isInstalled ? .green : .accentColor)
            .disabled(isDownloading)
        }
        .padding(10)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle())
        .onTapGesture(perform: onTapCard)
    }

    private var placeholderPreview: some View {
        LinearGradient(
            colors: [Color(white: 0.16), Color(white: 0.10)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay(
            Image(systemName: "photo")
                .font(.title3)
                .foregroundStyle(.secondary.opacity(0.5))
        )
    }
}

private struct OnlineLUTDetailSheet: View {
    let item: OnlineLUTItem
    let isInstalled: Bool
    let isDownloading: Bool
    let onDownload: () -> Void
    let onCompareNow: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let url = item.previewURL {
                        AsyncImage(url: url) { phase in
                            if case .success(let img) = phase {
                                img.resizable()
                                    .scaledToFit()
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(item.baseProfile)
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.accentColor.opacity(0.2), in: Capsule())
                                .foregroundStyle(Color.accentColor)

                            Text(item.category)
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.white.opacity(0.08), in: Capsule())
                        }

                        Text(item.title)
                            .font(.title2.bold())
                        Text("作者：\(item.author) · 来源：\(item.sourceChannel.rawValue)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    if !item.description.isEmpty {
                        Text(item.description)
                            .font(.body)
                            .foregroundStyle(.primary.opacity(0.9))
                    }

                    VStack(spacing: 10) {
                        Button {
                            onCompareNow()
                        } label: {
                            Label("用我的照片对比效果", systemImage: "slider.horizontal.3")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isDownloading)

                        Button {
                            onDownload()
                        } label: {
                            Label(isInstalled ? "已保存到本地库" : "仅下载到本地库", systemImage: isInstalled ? "checkmark" : "arrow.down.circle")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                        .disabled(isDownloading || isInstalled)
                    }
                    .padding(.top, 8)
                }
                .padding()
            }
            .navigationTitle("LUT 详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
