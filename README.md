# ghostWriter Markdown for Mac

ghostWriter Markdown is a native macOS editor for writing, previewing, and
exporting Markdown. It opens files directly from Finder and can share a
Library with ghostWriter Markdown on iPhone and iPad through iCloud Drive.

Marco Salsiccia, a blind developer, created ghostWriter with VoiceOver,
keyboard navigation, and low-vision accessibility in mind.

## Requirements

The app targets macOS 14 or later. The project was built with Xcode 27.2.
Xcode resolves ZIPFoundation 0.9.20 through Swift Package Manager.

## Build and run

```sh
git clone https://github.com/Marconiusiii/ghostWriter-Mac.git
cd ghostWriter-Mac
open ghostWriterMac/ghostWriterMac.xcodeproj
```

1. Let Xcode finish resolving packages.
2. Select the `ghostWriterMac` scheme and My Mac as the destination.
3. In the app target's Signing & Capabilities tab, select your development
	team. If you use your own team, set a unique bundle identifier and select
	an iCloud container registered to that team. Update `DocumentStorage.containerID`
	in [DocumentStorage.swift](ghostWriterMac/ghostWriterMac/Model/DocumentStorage.swift)
	to match.
4. Press Command-R to build and run.

For a quick check, press Command-N, type `# Hello`, then press Command-R
in the editor to open the rendered document.

## Run background checks

From the repository root, run the following command.

```sh
./BackgroundChecks/run-checks.sh
```

The script builds the Mac app and runs the checks without launching the app.
The untitled and external document checks currently try to read Word exports
as plain text, so the suite can stop with a file format error.

## Development

See the [Mac design system](Documentation/DesignSystem.md) for guidance on
native controls, keyboard access, VoiceOver, and contrast. Use tabs for
source indentation.

## License

Copyright 2026 Marco Salsiccia. Released under the [MIT License](LICENSE).

ZIPFoundation is distributed under its [own MIT license](https://github.com/weichsel/ZIPFoundation/blob/22787ffb59de99e5dc1fbfe80b19c97a904ad48d/LICENSE).
