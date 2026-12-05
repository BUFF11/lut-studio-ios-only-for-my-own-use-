import SwiftUI

private enum DiscoverInstallFilter: String, CaseIterable, Identifiable {
    case all = "全部状态"
    case notInstalled = "未下载"
    case installed = "已安装"

    var id: String { rawValue }
}

private enum DiscoverSortOrder: String, CaseIterable, Identifiable {
    case defaultOrder = "默认排序"
    case byDownloads = "热门下载"
    case byNewest = "最新上线"
    case byTitle = "按名称"
    case byAuthor = "按作者"

    var id: String { rawValue }
}

struct DiscoverView: View {
    @Environment(LUTStore.self) private var store
    @Environment(OnlineCatalogService.self) private var catalog

    @State private var selectedChannel: OnlineLUTChannel = .lumixArchive
    @State private var searchText = ""
    @State private var selectedTopChip = "全部"
    @State private var selectedGenre = "全部用途"
    @State private var selectedBaseProfile = "全部底色"
    @State private var selectedCountry = "全部国家"
    @State private var selectedAuthor = "全部作者"
    @State private var installFilter: DiscoverInstallFilter = .all
    @State private var sortOrder: DiscoverSortOrder = .byDownloads

    @State private var selectedItem: OnlineLUTItem?
    @State private var showingAddFeedSheet = false
    @State private var showingInfoSheet = false
    @State private var newFeedName = ""
    @State private var newFeedURL = ""

    private var currentItems: [OnlineLUTItem] {
        switch selectedChannel {
        case .lumixArchive: return catalog.lumixArchiveItems
        case .songying: return catalog.songyingItems
        case .customFeed: return catalog.customItems
        }
    }

    private var currentError: String? {
        switch selectedChannel {
        case .lumixArchive: return catalog.lumixArchiveError
        case .songying: return catalog.songyingError
        case .customFeed: return catalog.customError
        }
    }

    private var isLoading: Bool {
        switch selectedChannel {
        case .lumixArchive: return catalog.isLoadingLumixArchive
        case .songying: return catalog.isLoadingSongying
        case .customFeed: return catalog.isLoadingCustom
        }
    }

    private var topChips: [String] {
        if selectedChannel == .lumixArchive {
            var counts: [String: Int] = [:]
            for item in currentItems {
                for scene in item.scenes where !scene.isEmpty {
                    counts[scene, default: 0] += 1
                }
            }
            let sortedScenes = counts.keys.sorted { (counts[$0] ?? 0) > (counts[$1] ?? 0) }
            return ["全部"] + sortedScenes
        } else {
            let ordered = ["LUT上新", "人像", "户外", "室内"]
            let existing = Set(currentItems.map(\.category).filter { !$0.isEmpty })
            let known = ordered.filter { existing.contains($0) }
            let extras = existing.subtracting(ordered).sorted()
            return ["全部"] + known + extras
        }
    }

    private var genres: [String] {
        let list = Set(currentItems.map(\.genreName).filter { !$0.isEmpty }).sorted()
        return list.isEmpty ? [] : ["全部用途"] + list
    }

    private var baseProfiles: [String] {
        let profiles = Set(currentItems.map(\.baseProfile).filter { !$0.isEmpty }).sorted()
        return ["全部底色"] + profiles
    }

    private var countries: [String] {
        let list = Set(currentItems.map(\.countryName).filter { !$0.isEmpty }).sorted()
        return list.isEmpty ? [] : ["全部国家"] + list
    }

    private var authors: [String] {
        let list = Set(currentItems.map(\.author).filter { !$0.isEmpty }).sorted()
        return ["全部作者"] + list
    }

    private var hasActiveFilters: Bool {
        selectedTopChip != "全部" ||
        selectedGenre != "全部用途" ||
        selectedBaseProfile != "全部底色" ||
        selectedCountry != "全部国家" ||
        selectedAuthor != "全部作者" ||
        installFilter != .all ||
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var filteredItems: [OnlineLUTItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = currentItems.filter { item in
            if selectedTopChip != "全部" {
                if selectedChannel == .lumixArchive {
                    if !item.scenes.contains(selectedTopChip) { return false }
                } else if item.category != selectedTopChip {
                    return false
                }
            }
            if selectedGenre != "全部用途" && item.genreName != selectedGenre { return false }
            if selectedBaseProfile != "全部底色" && item.baseProfile != selectedBaseProfile { return false }
            if selectedCountry != "全部国家" && item.countryName != selectedCountry { return false }
            if selectedAuthor != "全部作者" && item.author != selectedAuthor { return false }

            let installed = isInstalled(item)
            switch installFilter {
            case .all: break
            case .installed: if !installed { return false }
            case .notInstalled: if installed { return false }
            }

            if q.isEmpty { return true }
            return item.title.lowercased().contains(q) ||
                item.author.lowercased().contains(q) ||
                item.description.lowercased().contains(q) ||
                item.baseProfile.lowercased().contains(q) ||
                item.styleName.lowercased().contains(q) ||
                item.countryName.lowercased().contains(q) ||
                item.category.lowercased().contains(q) ||
                item.scenes.contains(where: { $0.lowercased().contains(q) })
        }

        switch sortOrder {
        case .defaultOrder:
            return filtered
        case .byDownloads:
            return filtered.sorted { $0.downloads > $1.downloads }
        case .byNewest:
            return filtered.sorted { $0.releasedAt > $1.releasedAt }
        case .byTitle:
            return filtered.sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
        case .byAuthor:
            return filtered.sorted { $0.author.localizedCompare($1.author) == .orderedAscending }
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
                .onChange(of: selectedChannel) { _, newValue in
                    resetFilters()
                    sortOrder = (newValue == .lumixArchive) ? .byDownloads : .defaultOrder
                    Task { await loadCurrentChannelIfNeeded() }
                }

                if selectedChannel == .customFeed {
                    customFeedHeader
                }

                if topChips.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(topChips, id: \.self) { chip in
                                Button {
                                    selectedTopChip = chip
                                } label: {
                                    Text(chip)
                                        .font(.caption.weight(.medium))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(
                                            selectedTopChip == chip ? Color.accentColor : Color.white.opacity(0.08),
                                            in: Capsule()
                                        )
                                        .foregroundStyle(selectedTopChip == chip ? .white : .primary)
                                }
                            }
                        }
                        .padding(.horizontal)
                    }
                }

                if !currentItems.isEmpty {
                    multiFilterBar
                }

                Group {
                    if isLoading && currentItems.isEmpty {
                        Spacer()
                        ProgressView(selectedChannel == .lumixArchive
                                     ? "正在加载 LUMIX Lab 210 款创作者 LUT…"
                                     : "正在实时加载在线 LUT 库…")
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
                        ContentUnavailableView {
                            Label(
                                selectedChannel == .customFeed && store.customFeeds.isEmpty ? "尚未添加自定义 LUT 源" : "没有匹配的 LUT",
                                systemImage: "sparkles"
                            )
                        } description: {
                            Text(selectedChannel == .customFeed && store.customFeeds.isEmpty
                                 ? "点击右上角 + 添加你的 GitHub JSON LUT 列表，长期稳定更新。"
                                 : "尝试更换搜索关键词或重置筛选条件。")
                        } actions: {
                            if hasActiveFilters {
                                Button("重置筛选") { resetFilters() }
                                    .buttonStyle(.bordered)
                            }
                        }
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
            .searchable(text: $searchText, prompt: "搜索名称、作者、国家、场景（如复古/胶片/V-Log）")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingInfoSheet = true
                    } label: {
                        Image(systemName: "info.circle")
                    }
                    .accessibilityLabel("数据来源说明")
                }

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
            .sheet(isPresented: $showingInfoSheet) {
                dataSourcesInfoSheet
            }
        }
    }

    // MARK: - Multi-Dimensional Filter Bar

    private var multiFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Text("共 \(filteredItems.count) 个")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 2)

                if !genres.isEmpty {
                    Menu {
                        ForEach(genres, id: \.self) { g in
                            Button {
                                selectedGenre = g
                            } label: {
                                HStack {
                                    Text(g)
                                    if selectedGenre == g { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    } label: {
                        filterChipLabel(title: selectedGenre, isActive: selectedGenre != "全部用途")
                    }
                }

                Menu {
                    ForEach(baseProfiles, id: \.self) { profile in
                        Button {
                            selectedBaseProfile = profile
                        } label: {
                            HStack {
                                Text(profile)
                                if selectedBaseProfile == profile { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    filterChipLabel(
                        title: selectedBaseProfile,
                        isActive: selectedBaseProfile != "全部底色"
                    )
                }

                if !countries.isEmpty {
                    Menu {
                        ForEach(countries, id: \.self) { c in
                            Button {
                                selectedCountry = c
                            } label: {
                                HStack {
                                    Text(c)
                                    if selectedCountry == c { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    } label: {
                        filterChipLabel(title: selectedCountry, isActive: selectedCountry != "全部国家")
                    }
                }

                Menu {
                    ForEach(authors, id: \.self) { author in
                        Button {
                            selectedAuthor = author
                        } label: {
                            HStack {
                                Text(author)
                                if selectedAuthor == author { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    filterChipLabel(
                        title: selectedAuthor,
                        isActive: selectedAuthor != "全部作者"
                    )
                }

                Menu {
                    ForEach(DiscoverInstallFilter.allCases) { mode in
                        Button {
                            installFilter = mode
                        } label: {
                            HStack {
                                Text(mode.rawValue)
                                if installFilter == mode { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    filterChipLabel(
                        title: installFilter.rawValue,
                        isActive: installFilter != .all
                    )
                }

                Menu {
                    ForEach(DiscoverSortOrder.allCases) { order in
                        Button {
                            sortOrder = order
                        } label: {
                            HStack {
                                Text(order.rawValue)
                                if sortOrder == order { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    filterChipLabel(
                        title: sortOrder.rawValue,
                        isActive: sortOrder != .defaultOrder
                    )
                }

                if hasActiveFilters {
                    Button {
                        resetFilters()
                    } label: {
                        Text("重置")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.accentColor.opacity(0.2), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    private func filterChipLabel(title: String, isActive: Bool) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .bold))
        }
        .font(.caption2.weight(.medium))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            isActive ? Color.accentColor.opacity(0.22) : Color.white.opacity(0.08),
            in: Capsule()
        )
        .foregroundStyle(isActive ? Color.accentColor : .primary)
    }

    private func resetFilters() {
        selectedTopChip = "全部"
        selectedGenre = "全部用途"
        selectedBaseProfile = "全部底色"
        selectedCountry = "全部国家"
        selectedAuthor = "全部作者"
        installFilter = .all
        searchText = ""
    }

    // MARK: - Sheets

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
• description（介绍文字）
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

    private var dataSourcesInfoSheet: some View {
        NavigationStack {
            List {
                Section("LUMIX 全部（210 款创作者 LUT）") {
                    Text("直接读取你的 GitHub 档案仓库 BUFF11/lumix-lab-archive，包含全部 210 款 LUMIX Lab 创作者 LUT、前后对比样张与官方下载包，支持按场景、格调、国家、作者和关键词多维检索。更新仓库后下拉刷新即可同步。")
                        .font(.subheadline)
                }

                Section("松影俱乐部（实时联网）") {
                    Text("每次打开或下拉刷新都会实时联网拉取松下中国官网（panasonicshuma.cn）公开免费的实时 LUT 库（涵盖 LUT上新、人像、户外、室内全部分类）。")
                        .font(.subheadline)
                }

                Section("「本地库」会读取我的手机吗？") {
                    Text("不会。首次安装自带 6 款基础离线 LUT（含 V-Log → Rec.709 还原），你在「发现」页下载的 LUT 或从微信 / 文件导入的 .cube / .vlt / .zip 都会安全保存在本 App 专属沙盒内。")
                        .font(.subheadline)
                }
            }
            .navigationTitle("数据来源与说明")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("知道了") { showingInfoSheet = false }
                }
            }
        }
    }

    private func isInstalled(_ item: OnlineLUTItem) -> Bool {
        store.luts.contains { $0.sourceID == item.id }
    }

    private func loadCurrentChannelIfNeeded() async {
        switch selectedChannel {
        case .lumixArchive:
            if catalog.lumixArchiveItems.isEmpty { await catalog.fetchLumixArchive() }
        case .songying:
            if catalog.songyingItems.isEmpty { await catalog.fetchSongyingCatalog() }
        case .customFeed:
            if !store.customFeeds.isEmpty { await catalog.fetchCustomFeeds(store.customFeeds) }
        }
    }

    private func refreshCurrentChannel() async {
        switch selectedChannel {
        case .lumixArchive: await catalog.fetchLumixArchive(forceRefresh: true)
        case .songying: await catalog.fetchSongyingCatalog()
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
                RemotePreviewImage(url: item.previewURL, contentMode: .fill)
                    .frame(height: 118)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                HStack(spacing: 4) {
                    if !item.category.isEmpty {
                        Text(item.category)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.95))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.55), in: Capsule())
                    }
                    Text(item.baseProfile)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.65), in: Capsule())
                }
                .padding(6)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                HStack(spacing: 4) {
                    Text(item.countryName.isEmpty ? item.author : "\(item.author) · \(item.countryName)")
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if item.downloads > 0 {
                        Text("↓\(item.downloads)")
                            .monospacedDigit()
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)

                if !item.description.isEmpty {
                    Text(item.description)
                        .font(.caption2)
                        .foregroundStyle(.secondary.opacity(0.9))
                        .lineLimit(2)
                        .frame(minHeight: 28, alignment: .topLeading)
                }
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
}

private struct OnlineLUTDetailSheet: View {
    let item: OnlineLUTItem
    let isInstalled: Bool
    let isDownloading: Bool
    let onDownload: () -> Void
    let onCompareNow: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var beforeImage: UIImage?
    @State private var afterImage: UIImage?
    @State private var splitCompareMode = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let before = beforeImage, let after = afterImage {
                        VStack(spacing: 8) {
                            SplitCompareView(
                                originalImage: before,
                                gradedImage: after,
                                splitMode: splitCompareMode
                            )
                            .frame(height: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 14))

                            HStack {
                                Text("官方前后样张对比")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button(splitCompareMode ? "切换长按对比" : "切换分屏滑杆") {
                                    splitCompareMode.toggle()
                                }
                                .font(.caption.weight(.medium))
                            }
                        }
                    } else if let preview = item.afterPreviewURL ?? item.previewURL {
                        RemotePreviewImage(url: preview, contentMode: .fit)
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Text(item.styleName.isEmpty ? item.baseProfile : "\(item.baseProfile) · \(item.styleName)")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.accentColor.opacity(0.2), in: Capsule())
                                .foregroundStyle(Color.accentColor)

                            if !item.category.isEmpty {
                                Text(item.category)
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.white.opacity(0.08), in: Capsule())
                            }

                            if !item.countryName.isEmpty {
                                Text(item.countryName)
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.white.opacity(0.08), in: Capsule())
                            }
                        }

                        Text(item.title)
                            .font(.title2.bold())

                        let metaParts = [
                            "作者：\(item.author)",
                            item.downloads > 0 ? "下载：\(item.downloads)" : "",
                            !item.releasedAt.isEmpty ? "发布：\(item.releasedAt)" : "",
                            !item.fileSizeText.isEmpty ? item.fileSizeText : ""
                        ].filter { !$0.isEmpty }

                        Text(metaParts.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if !item.scenes.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(item.scenes, id: \.self) { scene in
                                        Text("#\(scene)")
                                            .font(.caption2)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color.white.opacity(0.08), in: Capsule())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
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
            .task(id: item.id) {
                guard let beforeURL = item.beforePreviewURL,
                      let afterURL = item.afterPreviewURL else { return }
                async let b = RemoteImageLoader.loadImage(from: beforeURL)
                async let a = RemoteImageLoader.loadImage(from: afterURL)
                beforeImage = await b
                afterImage = await a
            }
        }
    }
}
