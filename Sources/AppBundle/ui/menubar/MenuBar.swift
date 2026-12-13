import Common
import Foundation
import SwiftUI

@MainActor
func openConfigFile() {
    switch findCustomConfigUrl() {
        case .file(let url):
            NSWorkspace.shared.open(url)
        case .noCustomConfigExists:
            let createdUrl = try? ensureBootstrapConfigExistsIfNeeded()
            NSWorkspace.shared.open(createdUrl ?? preferredEditableConfigUrl())
        case .ambiguousConfigError:
            NSWorkspace.shared.open(preferredEditableConfigUrl())
    }
}

