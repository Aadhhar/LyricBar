

import Foundation
import Combine
import ServiceManagement

@MainActor
final class LoginItemManager: ObservableObject {

    static let shared = LoginItemManager()

    @Published private(set) var isEnabled = false

    @Published private(set) var requiresApproval = false

    @Published private(set) var error: String?

    private init() {

        refreshStatus()
    }

    // MARK: - Registration Status

    func refreshStatus() {

        let status = SMAppService.mainApp.status

        isEnabled = status == .enabled

        requiresApproval =
            status == .requiresApproval
    }

    // MARK: - Login Item Registration

    func setEnabled(_ enabled: Bool) {

        error = nil

        refreshStatus()

        do {

            if enabled {

                if !isEnabled && !requiresApproval {

                    try SMAppService.mainApp.register()
                }

            } else {

                if isEnabled || requiresApproval {

                    try SMAppService.mainApp.unregister()
                }
            }

        } catch {

            self.error = error.localizedDescription
        }

        refreshStatus()
    }

    // MARK: - System Settings

    func openSystemSettings() {

        SMAppService.openSystemSettingsLoginItems()
    }
}
