#!/bin/bash
set -euo pipefail

version=3.40.0
checksum=0527738de38be935dca6e9e0031d4700a07cb4ccf6e078939f330268bd482231
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"
curl -fsSL --proto '=https' --proto-redir '=https' -o source.tar.gz \
	"https://github.com/liblouis/liblouis/releases/download/v$version/liblouis-$version.tar.gz"
printf '%s  source.tar.gz\n' "$checksum" | shasum -a 256 -c -
tar -xzf source.tar.gz
sourceRoot="$work/liblouis-$version"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
for arch in arm64 x86_64; do
	echo "Building liblouis $version for $arch"
	mkdir "$arch"
	(
		cd "$arch"
		export MACOSX_DEPLOYMENT_TARGET=14.0
		"$sourceRoot/configure" --host="$arch-apple-darwin" \
			--enable-static --disable-shared --without-yaml --disable-ucs4 \
			CC="$(xcrun --sdk macosx -f clang)" \
			CFLAGS="-O2 -arch $arch -isysroot $sdk -mmacosx-version-min=14.0" > configure.log
		make -s -C gnulib -j4 > gnulib.log
		make -s -C liblouis -j4 > liblouis.log
	)
done
cmp arm64/liblouis/liblouis.h x86_64/liblouis/liblouis.h
xcrun lipo -create arm64/liblouis/.libs/liblouis.a x86_64/liblouis/.libs/liblouis.a -output liblouis.a
architectures="$(xcrun lipo -archs liblouis.a)"
echo "Built $architectures"
for arch in arm64 x86_64; do
	[[ " $architectures " == *" $arch "* ]] || exit 1
done
python3 "$here/copy-tables.py" "$sourceRoot/tables" "$work/tables"
mkdir -p "$here/module" "$here/tables"
cp liblouis.a "$here/"
cp arm64/liblouis/liblouis.h "$here/module/"
cp "$sourceRoot/COPYING.LESSER" "$here/LICENSE-LGPL-2.1.txt"
cp tables/* "$here/tables/"
