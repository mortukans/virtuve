//  ImagePrefetcher.swift — warms the shared URL cache for photos that are about to appear
//  (12a Švīko: the next cards), so `AsyncImage` (which loads through `URLSession.shared`)
//  finds them cached instead of flashing the placeholder first.

import Foundation

@MainActor
final class TonightImagePrefetcher {
    static let shared = TonightImagePrefetcher()

    /// URLs already requested this session (no duplicate downloads).
    private var requested: Set<URL> = []

    private init() {
        // The default shared cache is tiny (≈ 0.5 MB RAM / 10 MB disk) and skips any response
        // bigger than 5 % of its size, i.e. most food photos. Give it room for a deck of photos.
        let cache = URLCache.shared
        if cache.memoryCapacity < 32 * 1024 * 1024 { cache.memoryCapacity = 32 * 1024 * 1024 }
        if cache.diskCapacity < 150 * 1024 * 1024 { cache.diskCapacity = 150 * 1024 * 1024 }
    }

    func prefetch(_ urls: [URL]) {
        for url in urls where !requested.contains(url) {
            requested.insert(url)
            let request = URLRequest(url: url)
            if URLCache.shared.cachedResponse(for: request) != nil { continue }
            URLSession.shared.dataTask(with: request).resume()
        }
    }
}
