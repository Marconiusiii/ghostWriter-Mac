//
//  EditorPositionStore.swift
//  ghostWriter
//
//  Remembers a document's last insertion point without adding metadata to the
//  writer's markdown file. Positions use Swift Character offsets, matching the
//  editor, Outline, and Status Bar.
//

import Foundation

final class EditorPositionStore {
	static let shared = EditorPositionStore()

	private let defaults: UserDefaults
	private let storageKey: String
	private let useFullPath: Bool
	private var libraryRoot: URL?
	private var cloud: EditorPositionStore?

	func attachCloud(_ url: URL?) {
		cloud = url.map { root in
			let positions = EditorPositionStore(defaults: defaults, storageKey: "cloudEditingPositions")
			positions.useLibraryRoot(root)
			return positions
		}
	}

	private func owner(_ url: URL) -> EditorPositionStore {
		if let cloud, let root = cloud.libraryRoot, url.path.hasPrefix(root.path + "/") { return cloud }
		return self
	}

	init(
		defaults: UserDefaults = .standard,
		storageKey: String = "documentEditingPositions",
		useFullPath: Bool = false
	) {
		self.useFullPath = useFullPath
		self.defaults = defaults
		self.storageKey = storageKey
	}

	func useLibraryRoot(_ root: URL?) {
		libraryRoot = root.map(DocumentStorageKey.normalized)
	}

	func position(for url: URL) -> Int? {
		if owner(url) !== self { return owner(url).position(for: url) }
		return positions[key(for: url)] ?? positions[legacyKey(for: url)]
	}

	func save(position: Int, for url: URL) {
		if owner(url) !== self { return owner(url).save(position: position, for: url) }
		var updated = positions
		updated[key(for: url)] = max(0, position)
		defaults.set(updated, forKey: storageKey)
	}

	func migratePosition(from oldURL: URL, to newURL: URL) {
		migratePosition(
			from: oldURL,
			relativeTo: libraryRoot,
			to: newURL,
			relativeTo: libraryRoot
		)
	}

	func migratePosition(
		from oldURL: URL,
		relativeTo oldRoot: URL?,
		to newURL: URL,
		relativeTo newRoot: URL?
	) {
		let oldKey = key(for: oldURL, relativeTo: oldRoot)
		let newKey = key(for: newURL, relativeTo: newRoot)
		let oldLegacyKey = legacyKey(for: oldURL)

		var updated = positions
		let stablePosition = updated.removeValue(forKey: oldKey)
		let legacyPosition = updated.removeValue(forKey: oldLegacyKey)
		let position = stablePosition ?? legacyPosition
		if let position {
			updated[newKey] = position
			defaults.set(updated, forKey: storageKey)
		}
	}

	func removePosition(for url: URL) {
		if owner(url) !== self { return owner(url).removePosition(for: url) }
		var updated = positions
		let removedStable = updated.removeValue(forKey: key(for: url))
		let removedLegacy = updated.removeValue(forKey: legacyKey(for: url))
		guard removedStable != nil || removedLegacy != nil else { return }
		defaults.set(updated, forKey: storageKey)
	}

	private var positions: [String: Int] {
		defaults.dictionary(forKey: storageKey)?.reduce(into: [:]) { result, item in
			if let value = item.value as? NSNumber {
				result[item.key] = max(0, value.intValue)
			}
		} ?? [:]
	}

	private func key(for url: URL) -> String {
		key(for: url, relativeTo: libraryRoot)
	}

	private func key(for url: URL, relativeTo root: URL?) -> String {
		if useFullPath { return url.standardizedFileURL.path }
		return root.map { DocumentStorageKey.key(for: url, relativeTo: $0) }
			?? DocumentStorageKey.key(for: url)
	}

	private func legacyKey(for url: URL) -> String {
		url.standardizedFileURL.path
	}
}

extension EditorPositionStore {
	func copyPositions(from source: EditorPositionStore, paths: [String], into folder: URL) {
		guard let root = source.libraryRoot else { return }
		let original = source.positions
		var updated = positions
		for path in paths {
			let file = root.appendingPathComponent(path)
			if let value = original[source.key(for: file)] ?? original[source.legacyKey(for: file)] {
				updated[key(for: folder.appendingPathComponent(path))] = value
			}
		}
		defaults.set(updated, forKey: storageKey)
	}

	func relocateTree(_ old: URL, to new: URL?, copying: Bool = false) {
		let origin = owner(old)
		let destination = new.map(owner) ?? origin
		let source = origin.key(for: old)
		let target = new.map { destination.key(for: $0) }
		var remaining = origin.positions
		var transferred = [String: Int]()
		for prefix in [origin.legacyKey(for: old), source] {
			for (path, value) in remaining where path == prefix || path.hasPrefix(prefix + "/") {
				if !copying { remaining.removeValue(forKey: path) }
				if let target { transferred[target + path.dropFirst(prefix.count)] = value }
			}
		}
		if !copying { defaults.set(remaining, forKey: origin.storageKey) }
		if !transferred.isEmpty {
			defaults.set(destination.positions.merging(transferred) { _, new in new }, forKey: destination.storageKey)
		}
	}
}
