import Foundation

/// File names for downloads into ~/Downloads (spec G6-07 §3.3): the page's name, cleaned; never overwrite,
/// `a.csv`, `a-2.csv`, `a-3.csv`… as Safari does.
public enum DownloadName {
    public static let fallback = "download"
    public static let maxSuffix = 9999

    /// The last path component, without control characters, ':' as '-', no leading dots or spaces.
    public static func clean(_ suggested: String) -> String {
        let last = suggested.split(separator: "/", omittingEmptySubsequences: true).last.map(String.init) ?? ""
        var s = String(last.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
        s = s.replacingOccurrences(of: ":", with: "-")
        while let f = s.first, f == "." || f == " " { s.removeFirst() }
        s = s.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? fallback : s
    }

    /// The first free name; nil when even `-9999` is taken.
    public static func unique(_ suggested: String, exists: (String) -> Bool) -> String? {
        let name = clean(suggested)
        if !exists(name) { return name }
        let (stem, ext): (String, String)
        if let dot = name.lastIndex(of: "."), dot != name.startIndex {
            (stem, ext) = (String(name[..<dot]), String(name[dot...]))
        } else {
            (stem, ext) = (name, "")
        }
        for n in 2...maxSuffix {
            let candidate = "\(stem)-\(n)\(ext)"
            if !exists(candidate) { return candidate }
        }
        return nil
    }
}
