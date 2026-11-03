import SwiftUI
import AppKit
import UniformTypeIdentifiers
import TeachshelfCore

struct LibraryWorkspace: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("libraryPresentation") private var presentation = "list"
    @StateObject private var importFeedback = ToolbarActionFeedback()
    @ViewState private var dropTarget = false
    @ViewState private var showInspector = false
    @ViewState private var showingCoursePlans = false
    @ViewState private var folderRequest: MaterialFolderRequest?
    @ViewState private var folderToEdit: MaterialFolder?
    @ViewState private var reorderTargetID: UUID?
    private var rows: [MaterialBrowserRow] { store.materialBrowserRows }
    private var items: [MaterialRecord] { rows.compactMap(\.material) }
    private var inspectorVisible: Bool { showInspector && !store.materialEditing }
    private var hasMaterialFilters: Bool { !store.search.isEmpty || store.categoryFilter != "全部类别" || store.formatFilter != "全部格式" }

    var body: some View {
        VStack(spacing: 0) {
            commandBar
            if let courseID = store.currentCourseID {
                let tasks = store.state.tasks.filter { $0.courseID == courseID && $0.completionRequired && !$0.isArchived && !$0.isCompleted && $0.cancelledAt == nil }
                if !tasks.isEmpty {
                    HStack(spacing: 12) {
                        Label("\(tasks.count) 个待完成计划", systemImage: "checklist").font(.caption.weight(.medium)).foregroundStyle(.primary)
                        Text(tasks.prefix(2).map(\.title).joined(separator: "  ·  ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Button("查看计划") { showingCoursePlans = true }.buttonStyle(.plain).foregroundStyle(theme.ink).font(.caption)
                    }.padding(.horizontal, 24).padding(.vertical, 10).background(theme.ink.opacity(0.06))
                }
            }
            Divider()
            GeometryReader { geometry in
                ZStack(alignment: .trailing) {
                    Group {
                        if rows.isEmpty {
                            VStack(spacing: 0) {
                                EmptyStateView(symbol: hasMaterialFilters ? "magnifyingglass" : "folder", title: hasMaterialFilters ? "没有匹配的资料" : (store.materialFolderID != nil ? "文件夹里还没有资料" : "这里还没有资料"), detail: hasMaterialFilters ? "尝试其他关键词，或清除类别与格式筛选。" : "导入资料，或将文件拖到这里；也可打开上方文件夹查看。")
                                Button {
                                    if hasMaterialFilters { store.search = ""; store.categoryFilter = "全部类别"; store.formatFilter = "全部格式" }
                                    else { presentImport() }
                                } label: {
                                    HStack(spacing: 8) {
                                        if !hasMaterialFilters { ToolbarImportArtwork(phase: reduceMotion ? 0 : importFeedback.progress) }
                                        Text(hasMaterialFilters ? "清除筛选" : "导入资料")
                                    }
                                }.buttonStyle(.bordered).padding(.bottom, 100)
                            }
                        } else if presentation == "covers" { coverGrid }
                        else { materialTable }
                    }.frame(width: geometry.size.width, height: geometry.size.height)
                    // Animate only the drawer, on a fixed canvas at the right edge.
                    // The material table keeps its viewport and scroll position.
                    ZStack(alignment: .trailing) {
                        if inspectorVisible {
                            Group {
                                if store.selectedMaterialIDs.count == 1, let material = store.selectedMaterial {
                                    MaterialInspector(material: material).id(material.id)
                                } else {
                                    VStack(spacing: 14) {
                                        Image(systemName: "info.circle").font(.system(size: 28)).foregroundStyle(.secondary)
                                        Text("资料信息").font(.headline)
                                        Text(store.selectedMaterialIDs.isEmpty ? "选择一份资料，查看和编辑名称、类别、标签与备注。" : "已选择多份资料，请选择一份查看详细信息。")
                                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                                    }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                            }
                                .frame(width: min(320, geometry.size.width * 0.44), height: geometry.size.height)
                                .background(Color(nsColor: .windowBackgroundColor))
                                .overlay(alignment: .leading) { Rectangle().fill(.quaternary).frame(width: 1) }
                                .shadow(color: .black.opacity(theme.isDark ? 0.22 : 0.08), radius: 12, x: -4, y: 0)
                                .transition(.offset(x: min(320, geometry.size.width * 0.44)))
                        }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .trailing)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: inspectorVisible)
                    .zIndex(1)
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .overlay {
            if dropTarget {
                RoundedRectangle(cornerRadius: 12).fill(theme.selection).overlay {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(theme.ink, style: StrokeStyle(lineWidth: 2, dash: [8, 5]))
                }.padding(8).allowsHitTesting(false)
            }
        }
        .onDrop(of: [.teachshelfMaterial, .fileURL], isTargeted: $dropTarget) { providers in
            if providers.contains(where: { $0.hasItemConformingToTypeIdentifier(UTType.teachshelfMaterial.identifier) }) {
                return store.acceptMaterialDrop(providers)
            }
            FileDropLoader.load(providers) { urls in store.importURLs = urls; store.showingImport = !urls.isEmpty }
            return true
        }
        .onDisappear { importFeedback.cancel() }
        .onChange(of: store.navigation) { _, _ in importFeedback.cancel() }
        .onAppear { if store.selectedMaterialIDs.count == 1 { showInspector = true } }
        .onChange(of: store.selectedMaterialIDs) { _, ids in
            if ids.isEmpty { showInspector = false }
            else if ids.count == 1 { showInspector = true }
        }
        .sheet(isPresented: $showingCoursePlans) {
            PlanListSheet(courseID: store.currentCourseID, pendingOnly: true)
        }
        .sheet(item: $folderToEdit) { folder in MaterialFolderEditor(folder: folder, inheritedColor: store.courseColor(folder.courseID)).environmentObject(store) }
        .sheet(item: $folderRequest) { request in MaterialFolderSheet(ids: request.ids, parentID: request.parentID).environmentObject(store) }
    }

    private var subtitle: String {
        if let id = store.currentCourseID, let course = store.state.courses.first(where: { $0.id == id }) {
            return [course.semester, course.teacher, course.isArchived ? "已归档" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return "课件、教材与灵感，井然有序。"
    }

    private var courseEditAction: (() -> Void)? {
        guard let course = store.state.courses.first(where: { $0.id == store.currentCourseID }) else { return nil }
        return {
            guard store.beforeLeavingMaterial?() != false else { return }
            store.courseToEdit = course
            store.showingCourseEditor = true
        }
    }

    private var commandBar: some View {
        WorkspaceCommandBar(title: store.title, subtitle: subtitle,
                            countLabel: "\(store.materialBrowserSelectableIDs.count) 份", titleAction: courseEditAction) {
            EmptyView()
        } controls: {
            HStack(spacing: 8) {
                folderNavigation
                Spacer(minLength: 4)
                ZStack(alignment: .trailing) {
                    filters.opacity(store.materialEditing ? 0 : 1).allowsHitTesting(!store.materialEditing).accessibilityHidden(store.materialEditing)
                    editingBar.opacity(store.materialEditing ? 1 : 0).allowsHitTesting(store.materialEditing).accessibilityHidden(!store.materialEditing)
                }.fixedSize(horizontal: true, vertical: false)
                WorkspaceIconButton(title: store.materialEditing ? "完成资料编辑" : "编辑资料",
                                    symbol: store.materialEditing ? "checkmark" : "pencil",
                                    selected: store.materialEditing) {
                    guard store.beforeLeavingMaterial?() != false else { return }
                    store.materialEditing.toggle()
                }
            }.frame(height: 32)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: store.materialEditing)
        }
    }

    private var filters: some View {
        HStack(spacing: 8) {
            ChoiceMenu("格式", selection: $store.formatFilter,
                       options: store.fileTypes.map { ChoiceOption(value: $0, title: $0) })
                .iconOnly("doc", active: store.formatFilter != "全部格式")
            ChoiceMenu("类别", selection: $store.categoryFilter,
                       options: (["全部类别"] + store.categories).map { ChoiceOption(value: $0, title: $0) })
                .iconOnly("tag", active: store.categoryFilter != "全部类别")
            if let courseID = store.currentCourseID {
                ChoiceMenu("资料排序", selection: Binding(get: { store.materialSortMode }, set: { mode in
                    store.perform { try store.repository.setMaterialSort(mode, courseID: courseID) }
                }), options: MaterialSortMode.allCases.map { ChoiceOption(value: $0, title: $0.title) })
                    .iconOnly("arrow.up.arrow.down")
            } else {
                ChoiceMenu("排序", selection: $store.sort,
                           options: ["最近添加", "名称", "最近打开", "文件大小"].map { ChoiceOption(value: $0, title: $0) })
                    .iconOnly("arrow.up.arrow.down")
            }
            Divider().frame(height: 20)
            if store.currentCourseID != nil {
                WorkspaceIconButton(title: "新建文件夹", symbol: "folder.badge.plus") { organize([]) }
            }
            Button(action: presentImport) {
                ToolbarImportArtwork(phase: reduceMotion ? 0 : importFeedback.progress).frame(width: 34, height: 32)
            }.buttonStyle(WorkspaceControlStyle())
                .accessibilityLabel("导入资料").help("导入文件或文件夹 · ⌘O").disabled(store.isBusy)
            Divider().frame(height: 20)
            HStack(spacing: 4) {
                WorkspaceIconButton(title: "列表视图", symbol: "list.bullet", selected: presentation == "list") { presentation = "list" }
                WorkspaceIconButton(title: "封面视图", symbol: "square.grid.2x2", selected: presentation == "covers") { presentation = "covers" }
            }
            WorkspaceIconButton(title: inspectorVisible ? "隐藏资料信息" : "显示资料信息", symbol: "sidebar.right", selected: inspectorVisible) {
                guard store.beforeLeavingMaterial?() != false else { return }
                showInspector.toggle()
            }
        }
    }

    private func presentImport() {
        let location = store.workspaceLocation
        let repository = store.repository
        importFeedback.start(reduceMotion: reduceMotion, timing: .immediate) {
            guard store.repository === repository, store.workspaceLocation == location, !store.isBusy else { return }
            store.chooseImport()
        }
    }

    private var materialTable: some View {
        MaterialListView(items: items,
                         selection: Binding(get: { store.selectedMaterialIDs }, set: { store.selectMaterials($0) }),
                         theme: theme,
                         courseName: { store.courseName($0) }, courseColor: { store.courseColor($0) },
                         folderColor: { store.materialFolderColor($0) },
                         resolveURL: { try? store.repository.resolveURL($0) },
                         onOpen: { store.openMaterial($0) },
                         onQuickLook: { QuickLookController.shared.show(try? store.repository.resolveURL($0)) },
                         onReveal: { if let url = try? store.repository.resolveURL($0) { store.revealURL(url) } },
                         onFavorite: { store.favorite($0) }, onRemove: { store.removeMaterials($0) },
                         browserRows: rows,
                         onToggleFolder: { store.toggleMaterialFolder($0.id) }, onOpenFolder: { store.openMaterialFolder($0.id) },
                         onRevealFolder: { store.revealMaterialFolder($0) },
                         onEditFolder: { folderToEdit = $0 }, onDissolveFolder: { store.dissolveMaterialFolder($0) },
                         onMoveToFolder: { ids, folderID in
                             guard let courseID = store.currentCourseID else { return }
                             store.perform { try store.repository.moveMaterials(ids: ids, to: folderID, courseID: courseID); store.selectedMaterialIDs.subtract(ids) }
                         },
                         editing: store.materialEditing, dragData: { store.materialDragData($0) },
                         onReorder: store.canReorderMaterials ? { ids, target in store.reorderMaterials(ids, before: target) } : nil,
                         onGroup: store.currentCourseID != nil ? { ids in organize(ids) } : nil,
                         onExport: { store.exportMaterials($0) }, onCopy: { store.copyMaterials($0) })
    }

    private var coverGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155, maximum: 200), spacing: 24)], alignment: .leading, spacing: 26) {
                ForEach(store.materialCoverRows) { row in
                    if let material = row.material { coverCard(material) }
                    else { folderCoverCard(row) }
                }
            }.padding(24)
        }.background(Color(nsColor: .underPageBackgroundColor).opacity(0.35))
            .focusable().focusEffectDisabled()
            .onKeyPress(.space) {
                guard let material = store.selectedMaterial else { return .ignored }
                QuickLookController.shared.show(try? store.repository.resolveURL(material)); return .handled
            }
    }
    private func coverCard(_ material: MaterialRecord) -> some View {
        MaterialCoverCard(material: material, url: try? store.repository.resolveURL(material),
                          courseName: store.courseName(material.courseID), courseColor: store.courseColor(material.courseID),
                          selected: store.selectedMaterialIDs.contains(material.id),
                          selectionColor: store.materialEditing ? store.materialSelectionColor(material) : nil)
            .contentShape(Rectangle())
            .overlay(alignment: .topLeading) {
                if store.materialEditing {
                    MaterialSelectionToggle(title: material.title, selected: store.selectedMaterialIDs.contains(material.id),
                                            color: store.materialSelectionColor(material)) {
                        selectCover(material.id, extending: true)
                    }.frame(width: 18, height: 18).padding(8)
                }
            }
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(reorderTargetID == material.id ? theme.ink : .clear, lineWidth: 2).allowsHitTesting(false) }
            .onTapGesture(count: 2) { if !store.materialEditing { store.openMaterial(material) } }
            .onTapGesture { selectCover(material.id, extending: store.materialEditing || NSEvent.modifierFlags.contains(.command)) }
            .accessibilityAction { selectCover(material.id, extending: store.materialEditing) }
            .contextMenu { materialMenu(material, ids: store.selectedMaterialIDs.contains(material.id) ? store.selectedVisibleMaterialIDs : [material.id]) }
            .onDrag { store.materialProvider(material) }
            .onDrop(of: [.teachshelfMaterial], isTargeted: Binding(get: { reorderTargetID == material.id }, set: { targeted in
                if targeted && store.canReorderMaterials { reorderTargetID = material.id }
                else if reorderTargetID == material.id { reorderTargetID = nil }
            })) { providers in store.acceptMaterialDrop(providers, before: material.id) }
    }

    @ViewBuilder private func materialMenu(_ material: MaterialRecord, ids: Set<UUID>) -> some View {
        Button("打开资料") { store.openMaterial(material) }
        Button("快速查看") { QuickLookController.shared.show(try? store.repository.resolveURL(material)) }
        Button("在 Finder 中显示") { if let url = try? store.repository.resolveURL(material) { store.revealURL(url) } }
        Button("拷贝") { store.copyMaterials(ids) }
        Button(material.isFavorite ? "取消收藏" : "收藏") { store.favorite(material) }
        Divider()
        if store.currentCourseID != nil { Button("移入文件夹…") { organize(ids) } }
        Button("导出为 ZIP…") { store.exportMaterials(ids) }
        Button("删除 \(ids.count) 份资料…", role: .destructive) { store.removeMaterials(ids) }
    }

    private func selectCover(_ id: UUID, extending: Bool) {
        var ids = extending ? store.selectedMaterialIDs : []
        if !ids.insert(id).inserted { ids.remove(id) }
        store.selectMaterials(ids)
    }

    private func organize(_ ids: Set<UUID>) {
        guard store.beforeLeavingMaterial?() != false else { return }
        folderRequest = MaterialFolderRequest(ids: ids, parentID: store.materialFolderID)
    }

    private var editingBar: some View {
        HStack(spacing: 8) {
            Text("已选择 \(store.selectedVisibleMaterialIDs.count) 份").font(.callout.weight(.medium))
            Button("全选") { store.selectMaterials(store.materialBrowserSelectableIDs) }.buttonStyle(.borderless)
            Button("取消选择") { store.selectMaterials([]) }.buttonStyle(.borderless).disabled(store.selectedVisibleMaterialIDs.isEmpty)
            WorkspaceIconButton(title: "移入文件夹", symbol: "folder.badge.plus") { organize(store.selectedVisibleMaterialIDs) }
                .disabled(store.currentCourseID == nil || store.selectedVisibleMaterialIDs.isEmpty)
            WorkspaceIconButton(title: "导出 ZIP", symbol: "square.and.arrow.up") { store.exportMaterials(store.selectedVisibleMaterialIDs) }
                .disabled(store.isBusy || store.selectedVisibleMaterialIDs.isEmpty)
            WorkspaceIconButton(title: "删除资料", symbol: "trash") { store.removeMaterials(store.selectedVisibleMaterialIDs) }
                .disabled(store.selectedVisibleMaterialIDs.isEmpty)
        }
    }

    private var folderNavigation: some View {
        HStack(spacing: 6) {
            Button(store.currentCourseID != nil ? "课程资料" : "资料") { store.openMaterialFolder(nil) }
                .buttonStyle(.plain).fixedSize()
                .onDrop(of: [.teachshelfMaterial], isTargeted: nil) { store.acceptMaterialDrop($0, into: nil, grouping: true) }
            ForEach(MaterialOrdering.folderPath(store.materialFolderID, in: store.state.materialFolders)) { folder in
                Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(.tertiary)
                Button(folder.name) { store.openMaterialFolder(folder.id) }.buttonStyle(.plain).lineLimit(1)
                    .help(MaterialOrdering.folderPath(folder.id, in: store.state.materialFolders).map(\.name).joined(separator: " / "))
                    .onDrop(of: [.teachshelfMaterial], isTargeted: nil) { store.acceptMaterialDrop($0, into: folder.id, grouping: true) }
            }
        }.font(.callout.weight(.medium)).frame(maxWidth: store.materialFolderID == nil ? nil : 190, alignment: .leading)
    }

    private func folderCoverCard(_ row: MaterialBrowserRow) -> some View {
        let folder = row.folder!
        let selected = !row.materialIDs.isEmpty && row.materialIDs.isSubset(of: store.selectedMaterialIDs)
        let color = store.materialFolderColor(folder.id) ?? store.courseColor(folder.courseID)
        return Button {
            if store.materialEditing {
                var ids = store.selectedMaterialIDs
                if selected { ids.subtract(row.materialIDs) } else { ids.formUnion(row.materialIDs) }
                store.selectMaterials(ids)
            } else { store.openMaterialFolder(folder.id) }
        } label: {
            MaterialFolderCoverCard(folder: folder, count: row.materialIDs.count, color: color,
                                    selected: selected, editing: store.materialEditing)
        }.buttonStyle(.plain)
            .accessibilityLabel("\(folder.name)，文件夹，\(row.materialIDs.count) 份资料")
            .accessibilityValue(selected ? "已选中" : "")
            .help(store.materialEditing ? "选择文件夹中的资料" : "打开文件夹")
            .contextMenu {
                Button("进入文件夹") { store.openMaterialFolder(folder.id) }
                Button("在 Finder 中显示") { store.revealMaterialFolder(folder) }
                Button("编辑名称与颜色…") { folderToEdit = folder }
                Button("解散文件夹…") { store.dissolveMaterialFolder(folder) }
            }
            .onDrop(of: [.teachshelfMaterial], isTargeted: nil) { store.acceptMaterialDrop($0, into: folder.id, grouping: true) }
    }

}

struct FileGlyph: View {
    let material: MaterialRecord
    let tint: Color
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5).fill(tint.opacity(0.10))
            Text(material.fileExtension.isEmpty ? "FILE" : String(material.fileExtension.prefix(4))).font(.system(size: 8, weight: .bold, design: .rounded)).foregroundStyle(tint)
        }
    }
}

enum FileDropLoader {
    static func load(_ providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
        Task { @MainActor in
            var urls: [URL] = []
            for provider in providers {
                let url: URL? = await withCheckedContinuation { continuation in
                    provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                        if let url = item as? URL { continuation.resume(returning: url) }
                        else if let data = item as? Data { continuation.resume(returning: URL(dataRepresentation: data, relativeTo: nil)) }
                        else if let text = item as? String { continuation.resume(returning: URL(string: text)) }
                        else { continuation.resume(returning: nil) }
                    }
                }
                if let url, url.isFileURL { urls.append(url) }
            }
            completion(urls)
        }
    }
}
