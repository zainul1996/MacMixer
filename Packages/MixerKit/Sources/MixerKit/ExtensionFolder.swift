import Foundation

/// Keep Chrome's unpacked extension outside the app bundle. Chrome may add local metadata.
public enum ExtensionFolder {
    public static var location: URL {
        URL.applicationSupportDirectory.appending(
            path: "MacMixer/MacMixer for Chrome", directoryHint: .isDirectory)
    }

    public static func prepare(from bundle: URL, at folder: URL = location) throws {
        let files = FileManager.default
        let manifest = "manifest.json"
        let required = [
            manifest, "worker.js", "media.js", "popup.html", "popup.js", "icon16.png", "icon32.png",
            "icon128.png",
        ]
        let contents = try required.map { try Data(contentsOf: bundle.appendingPathComponent($0)) }
        func identity(_ data: Data) throws -> String {
            guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                object["manifest_version"] as? Int == 3,
                let key = object["key"] as? String, !key.isEmpty
            else { throw CocoaError(.fileReadCorruptFile) }
            return key
        }
        let key = try identity(contents[0])
        let parent = folder.deletingLastPathComponent()
        try files.createDirectory(at: parent, withIntermediateDirectories: true)
        let exists = files.fileExists(atPath: folder.path)
        if exists {
            let current = try Data(contentsOf: folder.appendingPathComponent(manifest))
            guard try identity(current) == key,
                try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true,
                Set(try files.contentsOfDirectory(atPath: folder.path)).isSubset(
                    of: Set(required + ["_metadata", ".DS_Store"]))
            else { throw CocoaError(.fileWriteFileExists) }
            if zip(required, contents).allSatisfy({ name, data in
                (try? Data(contentsOf: folder.appendingPathComponent(name))) == data
            }) {
                return
            }
        }
        let temp = parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: temp) }
        for (name, data) in zip(required, contents) {
            try data.write(to: temp.appendingPathComponent(name))
        }
        if exists {
            _ = try files.replaceItemAt(folder, withItemAt: temp)
        } else {
            try files.moveItem(at: temp, to: folder)
        }
    }
}
