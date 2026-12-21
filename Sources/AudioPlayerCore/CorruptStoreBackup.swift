import Foundation

public enum CorruptStoreBackup {
    public static func backupURL(for fileURL: URL) -> URL {
        fileURL.appendingPathExtension("corrupt")
    }

    @discardableResult
    public static func preserveCorruptedFile(at fileURL: URL) -> URL? {
        let destination = backupURL(for: fileURL)
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: fileURL, to: destination)
            return destination
        } catch {
            return nil
        }
    }
}
