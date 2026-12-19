#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
sourceRoot=ghostWriterMac/ghostWriterMac
mkdir -p build/Checks
# Link the same pinned ZIPFoundation package used by the Mac target.
xcodebuild -quiet -project ghostWriterMac/ghostWriterMac.xcodeproj -scheme ghostWriterMac -configuration Debug -destination 'platform=macOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
products="$PWD/build/Build/Products/Debug"
xcrun swiftc -parse-as-library -enable-bare-slash-regex -default-isolation MainActor -module-cache-path "$PWD/build/Checks/Modules" \
	-I "$products" "$products/ZIPFoundation.o" "$sourceRoot"/PowerPoint/*.swift "$sourceRoot"/Word/*.swift "$sourceRoot"/Markdown/*.swift "$sourceRoot"/Export/*.swift \
	"$sourceRoot"/Model/*.swift "$sourceRoot"/Editor/Editor{Announcements,HeadingNavigation,StatusController,DocumentBuffer,SaveController,Session}.swift \
	"$sourceRoot"/Editor/RenderSession.swift "$sourceRoot"/Support/RenderSound.swift \
	"$sourceRoot"/Support/DateFormatting.swift "$sourceRoot"/Store/SupportStore.swift "$sourceRoot"/DesignSystem/GhostWriterAppearance.swift BackgroundChecks/*.swift \
	-o build/Checks/LibraryChecks
build/Checks/LibraryChecks "$sourceRoot/Assets.xcassets"
