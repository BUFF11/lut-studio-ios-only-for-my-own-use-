import SwiftUI
import UniformTypeIdentifiers

struct LocalLibraryView: View {
    @Environment(LUTStore.self) private var store

    @State private var searchText = ""
    @State private var onlyFavorites = false
    @State private var selectedTag = "全部"
    @State private var showingImporter = false
    @State private var editingTagsLUT: LocalLUT?
    @State private var tagInputText = ""

    private static let supportedTypes: [UTType] = {
        var list: [UTType] = [.zip, .plainText, .data]
        if let cube = UTType(filenameExtension: "cube") { list.append(cube) }
        if let vlt = UTType(filenameExtension: "vlt") { list.append(vlt) }
        return list
    }()

    private var filteredLUTs: [LocalLUT] {
        store.luts.filter { lut in
            if onlyFavorites && !lut.isFavorite { return false }
            if selectedTag != "全部" && !lut.tags.contains(selectedTag) { return false }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if q.isEmpty { return true }
            return lut.name.lowercased().contains(q) ||
                lut.author.lowercased().contains(q) ||
                lut.baseProfile.lowercased().contains(q) ||
                lut.tags.contains(where: { $0.lowercased().contains(q) })
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button {
                            onlyFavorites.toggle()
                        } label: {
                            Label("收藏", systemImage: onlyFavorites ? "star.fill" : "star")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(onlyFavorites ? Color.yellow.opacity(0.25) : Color.white.opacity(0.08), in: Capsule())
                                .foregroundStyle(onlyFavorites ? .yellow : .primary)
                        }

                        ForEach(["全部"] + store.allTags, id: \.self) { tag in
                            Button {
                                selectedTag = tag
                            } label: {
                                Text(tag)
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(selectedTag == tag ? Color.accentColor : Color.white.opacity(0.08), in: Capsule())
                                    .foregroundStyle(selectedTag == tag ? .white : .primary)
                            }
                        }
                    }
                    .padding(.horizontal)
                }

                if filteredLUTs.isEmpty {
                    ContentUnavailableView(
                        "暂无匹配的本地 LUT",
                        systemImage: "cube.transparent",
                        description: Text("点击右上角 + 导入 .cube / .vlt / .zip，或在「发现」页下载。")
                    )
                } else {
                    List {
                        ForEach(filteredLUTs) { lut in
                            LocalLUTRow(
                                lut: lut,
                                isBase: store.gradeSettings.baseLUTID == lut.id,
                                isLook: store.gradeSettings.lookLUTID == lut.id,
                                onToggleFavorite: { store.toggleFavorite(lut) },
                                onSetBase: { store.assignAsBaseLUT(lut) },
                                onSetLook: { store.assignAsLookLUT(lut) },
                                onEditTags: {
                                    editingTagsLUT = lut
                                    tagInputText = lut.tags.joined(separator: ", ")
                                }
                            )
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if !lut.isBuiltIn {
                                    Button(role: .destructive) {
                                        store.deleteLUT(lut)
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("本地 LUT 库")
            .searchable(text: $searchText, prompt: "搜索名称、标签、V-Log")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingImporter = true
                    } label: {
                        Label("导入", systemImage: "plus")
                    }
                }
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: Self.supportedTypes,
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    var count = 0
                    for url in urls {
                        if let imported = try? store.importFile(at: url) {
                            count += imported.count
                        }
                    }
                    if count == 0 {
                        store.showToast("未能导入所选文件，请检查格式")
                    }
                case .failure(let error):
                    store.showToast("导入取消：\(error.localizedDescription)")
                }
            }
            .alert("编辑标签", isPresented: Binding(
                get: { editingTagsLUT != nil },
                set: { if !$0 { editingTagsLUT = nil } }
            )) {
                TextField("用逗号分隔，例如：胶片, 人像, V-Log", text: $tagInputText)
                Button("保存") {
                    if let lut = editingTagsLUT {
                        let tags = tagInputText
                            .split(whereSeparator: { $0 == "," || $0 == "，" })
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                        store.updateTags(for: lut, tags: tags)
                    }
                    editingTagsLUT = nil
                }
                Button("取消", role: .cancel) { editingTagsLUT = nil }
            }
        }
    }
}

private struct LocalLUTRow: View {
    let lut: LocalLUT
    let isBase: Bool
    let isLook: Bool
    let onToggleFavorite: () -> Void
    let onSetBase: () -> Void
    let onSetLook: () -> Void
    let onEditTags: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(lut.name)
                            .font(.headline)
                            .lineLimit(1)

                        Text(lut.format.displayLabel)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))

                        Text(lut.baseProfile)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.2), in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(Color.accentColor)
                    }

                    if !lut.author.isEmpty || !lut.tags.isEmpty {
                        HStack(spacing: 6) {
                            if !lut.author.isEmpty {
                                Text(lut.author)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            ForEach(lut.tags.prefix(3), id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Spacer()

                Button(action: onToggleFavorite) {
                    Image(systemName: lut.isFavorite ? "star.fill" : "star")
                        .foregroundStyle(lut.isFavorite ? .yellow : .secondary)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Button(action: onSetBase) {
                    Text(isBase ? "✓ 底层 LUT" : "设为底层")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .tint(isBase ? .accentColor : .secondary)

                Button(action: onSetLook) {
                    Text(isLook ? "✓ 风格 LUT" : "设为风格")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .tint(isLook ? .accentColor : .secondary)

                Spacer()

                Button(action: onEditTags) {
                    Image(systemName: "tag")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .tint(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
