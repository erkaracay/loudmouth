import Foundation
import Observation
import Sparkle

/// Looks for a new version once a day and installs it when the user presses Update. Main thread only.
///
/// Nothing is downloaded before that, and Loudmouth never restarts by itself. A daily check that
/// fails, such as without a network, says nothing.
@Observable
final class Updates: NSObject {
    enum Stage: Equatable {
        case idle, checking, upToDate, installing
        case available(String)
        /// Percent, once the size is known.
        case downloading(Int?)
        case failed(String)
    }

    private(set) var stage = Stage.idle
    /// The new version, until it is installed.
    private(set) var found: String?
    private(set) var checksDaily = true
    /// False in a copy without an update key, such as before the first release.
    private(set) var isRunning = false

    @ObservationIgnored private var updater: SPUUpdater?
    /// The user pressed Update, so what the check finds is installed.
    @ObservationIgnored private var wanted = false
    /// The user asked while the daily check was still running.
    @ObservationIgnored private var askAgain = false
    @ObservationIgnored private var size: UInt64 = 0
    @ObservationIgnored private var received: UInt64 = 0

    func start() {
        guard updater == nil, Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else { return }
        MainActor.assumeIsolated {
            let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
            do {
                try updater.start()
            } catch {
                Log.write("updates are off: \(error.localizedDescription)")
                return
            }
            self.updater = updater
            checksDaily = updater.automaticallyChecksForUpdates
            isRunning = true
        }
    }

    var isBusy: Bool {
        switch stage {
        case .checking, .downloading, .installing: true
        default: false
        }
    }

    /// For the settings.
    var text: String? {
        switch stage {
        case .idle: nil
        case .checking: "Checking"
        case .upToDate: "This is the newest version."
        case .available(let version): "Version \(version) is available."
        case .downloading(let percent): percent.map { "Downloading \($0)%" } ?? "Downloading"
        case .installing: "Installing. Loudmouth opens again when it is done."
        case .failed(let reason): reason
        }
    }

    func check() { ask(install: false) }

    /// Checks again first, so that an offer that has been there for a while still brings the newest version.
    func install() { ask(install: true) }

    func setChecksDaily(_ on: Bool) {
        checksDaily = on
        MainActor.assumeIsolated { updater?.automaticallyChecksForUpdates = on }
    }

    /// For pictures and tests.
    func pretend(_ stage: Stage) {
        isRunning = true
        self.stage = stage
        if case .available(let version) = stage { found = version }
    }

    private func ask(install: Bool) {
        guard let updater, !isBusy else { return }
        wanted = install
        stage = install ? .downloading(nil) : .checking
        MainActor.assumeIsolated {
            if updater.sessionInProgress { askAgain = true } else { updater.checkForUpdates() }
        }
    }

    private func settle() { stage = found.map { .available($0) } ?? .idle }
}

// MARK: - What Sparkle reports

extension Updates: SPUUserDriver {
    /// Never asked, because Info.plist already says yes. The settings can turn it off.
    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}

    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        found = appcastItem.displayVersionString
        Log.write("version \(appcastItem.displayVersionString) is available")
        if wanted {
            wanted = false
            stage = .downloading(nil)
            reply(.install)
        } else {
            // Ends this check. The next one finds it again, or something newer.
            if !askAgain { settle() }
            reply(.dismiss)
        }
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        found = nil
        stage = .upToDate
        acknowledgement()
    }

    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        Log.write("update failed: \(error as NSError)")
        stage = .failed(error.localizedDescription)
        acknowledgement()
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        size = 0
        received = 0
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) { size = expectedContentLength }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        received += length
        guard size > 0 else { return }
        let now = Stage.downloading(Int(min(received * 100 / size, 100)))
        if stage != now { stage = now }
    }

    func showDownloadDidStartExtractingUpdate() { stage = .installing }
    func showExtractionReceivedProgress(_ progress: Double) {}

    /// The user already said yes by pressing Update.
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        Log.write("installing the update")
        reply(.install)
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {}
    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) { acknowledgement() }

    /// Also comes after an error or an answer, which stay to be read.
    func dismissUpdateInstallation() { if isBusy, !askAgain { settle() } }
}

extension Updates: SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        guard askAgain else { return }
        DispatchQueue.main.async { [self] in
            askAgain = false
            updater.checkForUpdates()
        }
    }
}

/// Where this copy of the app is.
enum Place {
    /// True on the disk image, and in the hidden read-only place where macOS runs a download that was
    /// not moved. Updates cannot be installed there.
    static let isTemporary = (try? Bundle.main.bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false
}
