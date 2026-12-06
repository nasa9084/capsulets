import Foundation

/// Read text out of item providers (what the paste button or the share sheet hands over)
enum ClipsItemProviders {
    /// Plain text first. A web URL (without text) is stored as its string. Images and files are ignored
    static func text(from providers: [NSItemProvider]) async -> String? {
        for provider in providers {
            // A file URL can also be read as a String (its path URL), so skip files before trying text
            if provider.hasItemConformingToTypeIdentifier("public.file-url") { continue }
            if provider.canLoadObject(ofClass: String.self), let string = await loadString(provider) {
                return string
            }
            if provider.canLoadObject(ofClass: URL.self), let url = await loadURL(provider), !url.isFileURL {
                return url.absoluteString
            }
        }
        return nil
    }

    private static func loadString(_ provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: String.self) { string, _ in
                continuation.resume(returning: string)
            }
        }
    }

    private static func loadURL(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                continuation.resume(returning: url)
            }
        }
    }
}
