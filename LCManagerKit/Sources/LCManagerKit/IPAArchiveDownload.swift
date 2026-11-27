import Foundation

public struct IPAArchiveDownload: Sendable {
    public struct Progress: Sendable {
        public let received: Int64
        public let expected: Int64
    }

    public init() {}

    public func fetch(
        _ request: IPAInstallRequest, in directory: URL,
        onProgress: @escaping @Sendable (Progress) -> Void
    ) async throws -> URL {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 30
        let (result, continuation) = AsyncThrowingStream<URL, Error>.makeStream()
        let delegate = DownloadDelegate(directory: directory, result: continuation, onProgress: onProgress)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let archiveURL: URL
        switch request {
        case .archive(let url):
            archiveURL = try SourceClient.url(from: url.absoluteString)
        case .manifest(let url):
            archiveURL = try await fetchManifest(try SourceClient.url(from: url.absoluteString), using: session)
        }
        try Task.checkCancellation()
        session.downloadTask(with: archiveURL).resume()
        var iterator = result.makeAsyncIterator()
        let file = try await iterator.next()
        try Task.checkCancellation()
        guard let file else { throw IPAInstallError.invalidResponse }
        return file
    }

    private static func saveArchive(_ temporary: URL, from task: URLSessionDownloadTask, in directory: URL) throws -> URL {
        guard let response = task.response else { throw IPAInstallError.invalidResponse }
        try check(response)
        let candidates = [response.suggestedFilename ?? "", task.originalRequest?.url?.lastPathComponent ?? ""]
        let filename = candidates.map { ($0 as NSString).lastPathComponent }.first {
            ["ipa", "tipa"].contains(($0 as NSString).pathExtension.lowercased()) &&
                !$0.contains("\\") && $0.rangeOfCharacter(from: .controlCharacters) == nil && $0.utf8.count <= 255
        } ?? "Download.ipa"
        let destination = directory.appendingPathComponent(filename, isDirectory: false)
        try FileManager.default.moveItem(at: temporary, to: destination)
        return destination
    }

    private func fetchManifest(_ url: URL, using session: URLSession) async throws -> URL {
        let limit = 1_000_000
        let (bytes, response) = try await session.bytes(from: url)
        try Self.check(response)
        guard response.expectedContentLength <= limit else { throw IPAInstallError.manifestTooLarge }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw IPAInstallError.manifestTooLarge }
            data.append(byte)
        }
        return try IPAInstallRequest.archiveURL(fromManifest: data)
    }

    private static func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, let url = http.url,
              (try? SourceClient.url(from: url.absoluteString)) != nil else { throw IPAInstallError.invalidResponse }
        guard http.statusCode == 200 else { throw IPAInstallError.httpStatus(http.statusCode) }
    }

    private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
        let directory: URL
        let result: AsyncThrowingStream<URL, Error>.Continuation
        let onProgress: @Sendable (Progress) -> Void

        init(directory: URL, result: AsyncThrowingStream<URL, Error>.Continuation,
             onProgress: @escaping @Sendable (Progress) -> Void) {
            self.directory = directory
            self.result = result
            self.onProgress = onProgress
        }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            guard let url = request.url, (try? SourceClient.url(from: url.absoluteString)) != nil else {
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
            onProgress(Progress(received: totalBytesWritten, expected: totalBytesExpectedToWrite))
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
            do {
                result.yield(try IPAArchiveDownload.saveArchive(location, from: downloadTask, in: directory))
                result.finish()
            } catch {
                result.finish(throwing: error)
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if task is URLSessionDownloadTask {
                result.finish(throwing: error)
            }
        }
    }
}
