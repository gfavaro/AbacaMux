import Foundation

struct WorkspaceSidebarWindowViewModel: Hashable, Identifiable {
    let windowId: UInt32
    let workspaceName: String
    let appName: String
    let appBundleId: String?
    let appBundlePath: String?
    let title: String?
    let isFocused: Bool
    /// Lowercased window-level search fields, precomputed at build time so
    /// each search keystroke does not re-lowercase every row. Derived from
    /// the fields above, so equality is unchanged in effect.
    let searchText: String

    init(
        windowId: UInt32,
        workspaceName: String,
        appName: String,
        appBundleId: String?,
        appBundlePath: String?,
        title: String?,
        isFocused: Bool,
    ) {
        self.windowId = windowId
        self.workspaceName = workspaceName
        self.appName = appName
        self.appBundleId = appBundleId
        self.appBundlePath = appBundlePath
        self.title = title
        self.isFocused = isFocused
        searchText = [title, appName, appBundleId, appBundlePath]
            .compactMap { $0?.localizedLowercase }
            .joined(separator: " ")
    }

    var id: UInt32 { windowId }
}

struct WorkspaceSidebarTabGroupViewModel: Hashable, Identifiable {
    let representativeWindowId: UInt32
    let workspaceName: String
    let title: String
    let windowCount: Int
    let isFocused: Bool
    let tabs: [WorkspaceSidebarWindowViewModel]
    var searchVisibleTabs: [WorkspaceSidebarWindowViewModel]? = nil
    /// Lowercased group title for search; see the window model's `searchText`.
    let searchText: String

    init(
        representativeWindowId: UInt32,
        workspaceName: String,
        title: String,
        windowCount: Int,
        isFocused: Bool,
        tabs: [WorkspaceSidebarWindowViewModel],
        searchVisibleTabs: [WorkspaceSidebarWindowViewModel]? = nil,
    ) {
        self.representativeWindowId = representativeWindowId
        self.workspaceName = workspaceName
        self.title = title
        self.windowCount = windowCount
        self.isFocused = isFocused
        self.tabs = tabs
        self.searchVisibleTabs = searchVisibleTabs
        searchText = title.localizedLowercase
    }

    var id: String { "group:\(representativeWindowId)" }
}
