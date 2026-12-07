import Foundation

/// Locates bundled resources both inside the packaged .app and in SwiftPM dev runs.
///
/// SwiftPM's generated `Bundle.module` only looks next to the executable and at the
/// absolute build path, neither of which is valid inside a signed .app bundle. The
/// packaging script copies the resource bundle into `Contents/Resources`, so that
/// location is checked first.
enum Resources {
    private static let bundleName = "Giddyup_GiddyupKit.bundle"

    static let bundle: Bundle = {
        if let url = Bundle.main.resourceURL?.appendingPathComponent(bundleName),
           let packaged = Bundle(url: url) {
            return packaged
        }
        return Bundle.module
    }()

    static func url(_ path: String) -> URL? {
        let ns = path as NSString
        let dir = ns.deletingLastPathComponent
        let file = ns.lastPathComponent as NSString
        return bundle.url(
            forResource: file.deletingPathExtension,
            withExtension: file.pathExtension,
            subdirectory: dir.isEmpty ? nil : dir
        )
    }
}
