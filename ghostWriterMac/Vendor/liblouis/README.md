# Liblouis for macOS

ghostWriter uses [Liblouis 3.40.0](https://github.com/liblouis/liblouis/releases/tag/v3.40.0) for offline braille translation. The Mac target links the included universal static library and copies the tables and license into its resources. An ordinary build needs no Liblouis download or separate installation.

## Rebuild

From the repository root, with Xcode, Python 3 and the command-line build tools installed, run

```sh
ghostWriterMac/Vendor/liblouis/build-liblouis.sh
./BackgroundChecks/run-checks.sh
```

The script verifies the source archive against the SHA-256 published on the upstream release, builds the library and its gnulib support for arm64 and x86_64 targeting macOS 14, compares the generated headers and checks both architectures. It excludes the command-line tools. Keep the 16-bit wide character build option because the Swift bridge passes UTF-16 code units.

Update the archive, header and tables together. When changing versions, review the table inventory for obsolete files and update the regression checks. The 3.40.0 set contains 39 files including shared dependencies. The standalone checks use the tables from the built app.

## Translation compatibility

The Mac uses the same ten braille code choices as ghostWriter for iOS. A comparison against Liblouis 3.39.0 with the iOS tables found three differences in 80 samples. Spanish grades 1 and 2 render the underscore in `a_b` as dot 6. Spanish grade 2 contracts `tren` differently in `El tren de Madrid`. See the [3.40.0 release notes](https://liblouis.io/liblouis/2026/12/01/liblouis-release-3.40.0.html) and the rules in `es-chardefs.cti` and `es-g2.ctb`.

## Distribution review

Liblouis is licensed under LGPL 2.1 or later. See [the license](LICENSE-LGPL-2.1.txt) and retain the upstream notices in the header and individual tables. Before distributing a statically linked app, review Section 6, including corresponding source and relinking materials. The German dependency `countries.cti` contains both LGPL and GPL notices. Confirm the applicable terms with upstream before distribution.
