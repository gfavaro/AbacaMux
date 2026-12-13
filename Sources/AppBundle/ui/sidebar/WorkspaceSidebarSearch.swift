import Foundation

func workspaceSidebarFilteredWorkspaces(
    _ workspaces: [WorkspaceSidebarWorkspaceViewModel],
    query: String,
) -> [WorkspaceSidebarWorkspaceViewModel] {
    let terms = workspaceSidebarSearchTerms(query)
    guard !terms.isEmpty else { return workspaces }
    return workspaces.compactMap { workspaceSidebarFilteredWorkspace($0, terms: terms) }
}

/// Whitespace-only queries do not filter, so they never produce an empty result.
func workspaceSidebarShowsNoSearchMatches(query: String, pageWorkspaces: [WorkspaceSidebarWorkspaceViewModel]) -> Bool {
    pageWorkspaces.isEmpty && !workspaceSidebarSearchTerms(query).isEmpty
}

private func workspaceSidebarFilteredWorkspace(
    _ workspace: WorkspaceSidebarWorkspaceViewModel,
    terms: [String],
) -> WorkspaceSidebarWorkspaceViewModel? {
    // The workspace part of every item's searchable text, lowercased once
    // here instead of once per window per keystroke.
    let itemContextText = [workspace.displayName, workspace.name]
        .map(\.localizedLowercase)
        .joined(separator: " ")
    let matchingItems = workspace.items.compactMap { item in
        workspaceSidebarSearchResultItem(item, itemContextText: itemContextText, terms: terms)
    }
    if !matchingItems.isEmpty {
        return WorkspaceSidebarWorkspaceViewModel(
            name: workspace.name,
            projectId: workspace.projectId,
            displayName: workspace.displayName,
            sidebarLabel: workspace.sidebarLabel,
            isGeneratedName: workspace.isGeneratedName,
            monitorScopeId: workspace.monitorScopeId,
            monitorName: workspace.monitorName,
            isFocused: workspace.isFocused,
            isVisible: workspace.isVisible,
            items: matchingItems,
            moveDestinationNames: workspace.moveDestinationNames,
        )
    }
    if workspaceSidebarWorkspaceMatchesSearch(workspace, terms: terms) {
        return workspace
    }
    return nil
}

func workspaceSidebarSearchTerms(_ query: String) -> [String] {
    query
        .split(whereSeparator: { $0.isWhitespace })
        .map { String($0).localizedLowercase }
        .filter { !$0.isEmpty }
}

/// Splits `text` into plain and highlighted runs for the given search terms
/// (case-insensitive; overlapping matches merged). With no terms or no match,
/// the whole string is one plain run. Used to bold the matched parts of
/// workspace and window titles while a sidebar search is active.
func workspaceSidebarSearchHighlightRuns(_ text: String, terms: [String]) -> [(text: String, isHighlighted: Bool)] {
    guard !text.isEmpty, !terms.isEmpty else { return text.isEmpty ? [] : [(text, false)] }
    let nsText = text as NSString
    var ranges: [NSRange] = []
    for term in terms where !term.isEmpty {
        var searchRange = NSRange(location: 0, length: nsText.length)
        while searchRange.location < nsText.length {
            let found = nsText.range(of: term, options: [.caseInsensitive], range: searchRange)
            guard found.location != NSNotFound else { break }
            ranges.append(found)
            let nextLocation = found.location + max(found.length, 1)
            guard nextLocation <= nsText.length else { break }
            searchRange = NSRange(location: nextLocation, length: nsText.length - nextLocation)
        }
    }
    guard !ranges.isEmpty else { return [(text, false)] }
    ranges.sort { $0.location < $1.location }
    var merged: [NSRange] = []
    for range in ranges {
        if let last = merged.last, range.location <= last.location + last.length {
            let end = max(last.location + last.length, range.location + range.length)
            merged[merged.count - 1] = NSRange(location: last.location, length: end - last.location)
        } else {
            merged.append(range)
        }
    }
    var runs: [(text: String, isHighlighted: Bool)] = []
    var cursor = 0
    for range in merged {
        if range.location > cursor {
            runs.append((nsText.substring(with: NSRange(location: cursor, length: range.location - cursor)), false))
        }
        runs.append((nsText.substring(with: range), true))
        cursor = range.location + range.length
    }
    if cursor < nsText.length {
        runs.append((nsText.substring(with: NSRange(location: cursor, length: nsText.length - cursor)), false))
    }
    return runs
}

private func workspaceSidebarSearchResultItem(
    _ item: WorkspaceSidebarItemViewModel,
    itemContextText: String,
    terms: [String],
) -> WorkspaceSidebarItemViewModel? {
    switch item.kind {
        case .window(let window):
            if workspaceSidebarSearchTextMatches(window.searchText, context: itemContextText, terms: terms) {
                return item
            }
            return nil
        case .tabGroup(let group):
            let matchingTabs = group.tabs.filter { tab in
                workspaceSidebarSearchTextMatches(tab.searchText, context: itemContextText, terms: terms)
            }
            guard !matchingTabs.isEmpty || workspaceSidebarSearchTextMatches(
                group.searchText,
                context: itemContextText,
                terms: terms,
            ) else {
                return nil
            }
            return WorkspaceSidebarItemViewModel(kind: .tabGroup(WorkspaceSidebarTabGroupViewModel(
                representativeWindowId: group.representativeWindowId,
                workspaceName: group.workspaceName,
                title: group.title,
                windowCount: group.windowCount,
                isFocused: group.isFocused,
                tabs: group.tabs,
                searchVisibleTabs: matchingTabs,
            )))
    }
}

private func workspaceSidebarWorkspaceMatchesSearch(
    _ workspace: WorkspaceSidebarWorkspaceViewModel,
    terms: [String],
) -> Bool {
    workspaceSidebarSearchTextMatches(workspace.searchText, context: "", terms: terms)
}

/// Terms are already lowercased (`workspaceSidebarSearchTerms`) and both
/// texts are precomputed lowercase, so a keystroke only pays for substring
/// checks. A term may still match across the join boundary exactly as it
/// could when the fields were joined per keystroke.
private func workspaceSidebarSearchTextMatches(_ searchText: String, context: String, terms: [String]) -> Bool {
    let searchableText = context.isEmpty ? searchText : searchText + " " + context
    return terms.allSatisfy { searchableText.contains($0) }
}
