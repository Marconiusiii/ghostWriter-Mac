#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# The publication checks use the command-line translator independently of the app.
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
for tool in python3 lou_translate; do
	if ! command -v "$tool" >/dev/null; then
		echo "Install $tool to run the eBraille publication checks." >&2
		exit 1
	fi
done
sourceRoot=ghostWriterMac/ghostWriterMac
mkdir -p build/Checks
# Link the same pinned ZIPFoundation package used by the Mac target.
xcodebuild -quiet -project ghostWriterMac/ghostWriterMac.xcodeproj -scheme ghostWriterMac -configuration Debug -destination 'platform=macOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
products="$PWD/build/Build/Products/Debug"
louis=ghostWriterMac/Vendor/liblouis
resources="$products/ghostWriter Markdown.app/Contents/Resources"
diff -r "$louis/tables" "$resources/tables"
cmp "$louis/LICENSE-LGPL-2.1.txt" "$resources/LICENSE-LGPL-2.1.txt"
# Let Bundle.main find the built app's resources in the standalone check executable.
if [[ ! -L build/Checks/tables ]]; then
	ln -s "../Build/Products/Debug/ghostWriter Markdown.app/Contents/Resources/tables" build/Checks/tables
fi
[[ build/Checks/tables -ef "$resources/tables" ]]
for source in "$sourceRoot"/Resources/{PresentationStyles,WordStyles,CSSStyles}/*; do
	name=$(basename "$source")
	cmp "$source" "$resources/$name"
	if [[ ! -L "build/Checks/$name" ]]; then
		ln -s "$resources/$name" "build/Checks/$name"
	fi
	[[ "build/Checks/$name" -ef "$resources/$name" ]]
done
xcrun swiftc -parse-as-library -enable-bare-slash-regex -default-isolation MainActor -module-cache-path "$PWD/build/Checks/Modules" \
	-I "$louis/module" "$louis/liblouis.a" "$sourceRoot"/Braille/*.swift \
	-I "$products" "$products/ZIPFoundation.o" "$sourceRoot"/PowerPoint/*.swift "$sourceRoot"/Word/*.swift "$sourceRoot"/Markdown/*.swift "$sourceRoot"/Export/*.swift \
	"$sourceRoot"/Model/*.swift "$sourceRoot"/Editor/Editor{Announcements,HeadingNavigation,StatusController,DocumentBuffer,SaveController,Session}.swift \
	"$sourceRoot"/Editor/RenderSession.swift "$sourceRoot"/Support/RenderSound.swift \
	"$sourceRoot"/Support/DateFormatting.swift "$sourceRoot"/Store/SupportStore.swift "$sourceRoot"/DesignSystem/GhostWriterAppearance.swift BackgroundChecks/*.swift \
	-o build/Checks/LibraryChecks
build/Checks/LibraryChecks "$sourceRoot/Assets.xcassets"
