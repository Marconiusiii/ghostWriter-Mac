import Accessibility
import AudioToolbox
import SwiftUI

struct LibraryView: View {
	// Use the installed macOS transfer effect. Its location is not guaranteed
	// across releases, so leave transfers silent if the resource is unavailable.
	private static let transferSound: SystemSoundID? = {
		let directory = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system"
		let file = URL(fileURLWithPath: directory).appendingPathComponent("Volume Mount.aif")
		var sound: SystemSoundID = 0
		guard AudioServicesCreateSystemSoundID(file as CFURL, &sound) == noErr else { return nil }
		var uiSound: UInt32 = 1
		guard AudioServicesSetProperty(kAudioServicesPropertyIsUISound,
			UInt32(MemoryLayout<SystemSoundID>.size), &sound,
			UInt32(MemoryLayout<UInt32>.size), &uiSound) == noErr else {
			AudioServicesDisposeSystemSoundID(sound)
			return nil
		}
		return sound
	}()

	let store: DocumentStore
	@State private var initializedFocus = false
	@Environment(\.controlActiveState) private var state
	@Environment(\.undoManager) private var undoManager

	var body: some View {
		NavigationSplitView {
			LibrarySidebar(store: store)
		} detail: {
			Group {
				if store.location == .deleted {
					RecentlyDeletedView(store: store)
						.safeAreaInset(edge: .bottom) {
							if let url = store.trashSelection {
								HStack(spacing: GhostSpace.row) {
									Button("Restore") { store.restore(url) }.ghostPrimary()
									Button("Delete Permanently...", role: .destructive) {
										store.permanentDeletion = url
									}
									.buttonStyle(.bordered)
								}
								.padding(GhostSpace.row)
								.frame(maxWidth: .infinity)
								.background(GhostPalette.panel)
							}
						}
				} else {
					DocumentListView(store: store, initializedFocus: $initializedFocus)
				}
			}
			.frame(minWidth: GhostSize.list)
		}
		.navigationSplitViewStyle(.balanced)
		.trackDocumentDrag(store.documentDrag)
		.onChange(of: undoManager, initial: true) { _, manager in
			if let manager { store.libraryUndoManager = manager }
		}
		.onChange(of: state, initial: true) { _, value in
			guard value == .key else { return }
			if let window = NSApp.keyWindow {
				store.libraryUndoManager = undoManager ?? window.undoManager
				// SwiftUI installs the toolbar as the window becomes key.
				Task { @MainActor [weak window] in
					await Task.yield()
					window?.labelNativeToolbar(String(localized: "Library"))
				}
			}
			store.refreshOpenDocuments()
		}
		.onAppear {
			store.transferCompleted = {
				if let sound = Self.transferSound { AudioServicesPlaySystemSound(sound) }
			}
			store.completedAnnouncement = { message in
				guard let window = NSApp.keyWindow?.sheetParent ?? NSApp.keyWindow else { return }
				// Finish the current selection update before posting to the Library window.
				DispatchQueue.main.async { [weak window] in
					guard let window, window.isKeyWindow else { return }
					EditorAnnouncements.status(message, in: window)
				}
			}
			store.announceMovement = { message in
				var announcement = AttributedString(message)
				announcement.accessibilitySpeechAnnouncementPriority = .high
				AccessibilityNotification.Announcement(announcement).post()
			}
		}
		.onDisappear {
			store.completedAnnouncement = nil
			initializedFocus = false
			store.documentDrag.cancel()
		}
		.toolbar { LibraryToolbar(store: store) }
		.ghostToolbar()
		.frame(minHeight: GhostSize.windowHeight)
	}
}

private extension View {
	@ViewBuilder func trackDocumentDrag(_ drag: DocumentDrag) -> some View {
		if #available(macOS 26, *) {
			onDragSessionUpdated { session in
				if case .ended = session.phase { drag.cancel() }
			}
		} else {
			self
		}
	}
}
