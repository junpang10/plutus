import AppKit
import PlutusCore
import WebKit

/// Downloads into ~/Downloads, never overwriting (spec G6-07 §3.3).
@MainActor
final class Downloads: NSObject, WKDownloadDelegate {
    private let lang: Lang
    var onSaved: ((URL) -> Void)?
    var onFailed: ((String) -> Void)?
    private var destinations: [ObjectIdentifier: URL] = [:]
    /// Kept until finished or failed.
    private var active: [ObjectIdentifier: WKDownload] = [:]

    init(lang: Lang) { self.lang = lang }

    func track(_ download: WKDownload) {
        download.delegate = self
        active[ObjectIdentifier(download)] = download
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String) async -> URL? {
        let fm = FileManager.default
        guard let dir = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
            onFailed?("~/Downloads")
            return nil
        }
        guard let name = DownloadName.unique(suggestedFilename, exists: {
            fm.fileExists(atPath: dir.appendingPathComponent($0).path)
        }) else {
            onFailed?(suggestedFilename)
            return nil
        }
        let url = dir.appendingPathComponent(name)
        destinations[ObjectIdentifier(download)] = url
        return url
    }

    func downloadDidFinish(_ download: WKDownload) {
        active.removeValue(forKey: ObjectIdentifier(download))
        if let url = destinations.removeValue(forKey: ObjectIdentifier(download)) { onSaved?(url) }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        destinations.removeValue(forKey: ObjectIdentifier(download))
        active.removeValue(forKey: ObjectIdentifier(download))
        onFailed?(error.localizedDescription)
    }
}
