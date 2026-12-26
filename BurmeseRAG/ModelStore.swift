import CryptoKit
import Foundation
import Observation

/// Downloads, verifies and deletes the offline model. The download continues while the app is in the background.
@MainActor @Observable
final class ModelStore {
    enum State: Equatable { case missing, downloading(Double), verifying, ready }

    static let name = "Gemma 4 E2B"
    static let size: Int64 = 3_106_738_272
    nonisolated static let sha256 = "740185b21d22ceb83a11c3aa62ad5842ef32c70f6096d756bbee85a1e4ec34b8"
    static let source = URL(string: "https://huggingface.co/unsloth/gemma-4-E2B-it-GGUF/resolve/0314792d7f1f7e229411f620751375812bb9faf2/gemma-4-E2B-it-Q4_K_M.gguf")!
    nonisolated static let folder = URL.applicationSupportDirectory.appending(path: "models")
    nonisolated static let file = folder.appending(path: "gemma-4-E2B-it-Q4_K_M.gguf")
    nonisolated static let partial = folder.appending(path: "download.tmp")

    private(set) var state: State = .missing
    var errorMessage: String?

    /// Older iPhones do not have the memory for this model.
    let deviceIsLikelyTooSmall = ProcessInfo.processInfo.physicalMemory < 7_000_000_000

    private let delegate = DownloadDelegate()
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.background(withIdentifier: "com.aungthuhein.burmeserag.model")
        configuration.allowsCellularAccess = false
        session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        delegate.onProgress = { [weak self] fraction in
            Task { @MainActor in if case .downloading = self?.state { self?.state = .downloading(fraction) } }
        }
        delegate.onFinish = { [weak self] error in Task { @MainActor in await self?.finished(error) } }

        if FileManager.default.fileExists(atPath: Self.file.path) {
            state = .ready
        } else if FileManager.default.fileExists(atPath: Self.partial.path) {
            Task { await finished(nil) } // downloaded, but not yet verified
        } else {
            Task {
                if await session.allTasks.contains(where: { $0.state == .running }) { state = .downloading(0) }
            }
        }
    }

    func download() {
        errorMessage = nil
        let values = try? URL.applicationSupportDirectory.deletingLastPathComponent()
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let free = values?.volumeAvailableCapacityForImportantUsage, free < Self.size + 500_000_000 {
            errorMessage = "Not enough free space. Free at least 3.6 GB and try again."
            return
        }
        state = .downloading(0)
        session.downloadTask(with: Self.source).resume()
    }

    func cancel() {
        state = .missing
        Task { for task in await session.allTasks { task.cancel() } }
    }

    func delete() {
        try? FileManager.default.removeItem(at: Self.file)
        state = .missing
    }

    private func finished(_ error: String?) async {
        if let error {
            state = .missing
            errorMessage = error
            return
        }
        guard state != .verifying, FileManager.default.fileExists(atPath: Self.partial.path) else { return }
        state = .verifying
        let valid = await Task.detached { Self.verify(Self.partial) }.value
        do {
            guard valid else { throw CocoaError(.fileReadCorruptFile) }
            try? FileManager.default.removeItem(at: Self.file)
            try FileManager.default.moveItem(at: Self.partial, to: Self.file)
            var url = Self.file
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
            state = .ready
        } catch {
            try? FileManager.default.removeItem(at: Self.partial)
            state = .missing
            errorMessage = "The download was damaged. Please try again."
        }
    }

    private nonisolated static func verify(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            guard let data = try? handle.read(upToCount: 4 << 20), !data.isEmpty else { return false }
            hasher.update(data: data)
            return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined() == sha256
    }
}

private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    var onProgress: (Double) -> Void = { _ in }
    var onFinish: (String?) -> Void = { _ in }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else {
            return onFinish("The download server returned an error. Try again later.")
        }
        // The temporary file disappears when this method returns, so move it now.
        do {
            try FileManager.default.createDirectory(at: ModelStore.folder, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: ModelStore.partial)
            try FileManager.default.moveItem(at: location, to: ModelStore.partial)
            onFinish(nil)
        } catch {
            onFinish("Could not save the model.")
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, (error as? URLError)?.code != .cancelled else { return }
        onFinish("Download failed: \(error.localizedDescription)")
    }
}
