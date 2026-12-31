"""Check Mac translations and list wording that still needs Mac review."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
import subprocess
import xml.etree.ElementTree as XML

from HelpBookChecks import IDENTIFIER, Page, SOURCE, check_index, plist, require

ROOT = Path(__file__).resolve().parents[1]
APP = SOURCE.parent.parent
LANGUAGES = ("es", "nl", "de", "de-CH")
WELCOME = "Welcome to ghostWriter Markdown.md"


def arguments(text):
	# A translation may reorder arguments using explicit positions.
	result = []
	for match in re.finditer(r"%(?:(\d+)\$)?(lld|lf|d|@|%)", text):
		index, kind = match.groups()
		result.append((int(index or len(result) + 1), kind))
	return sorted(result)


def check_book(language):
	folder = SOURCE / "Contents/Resources" / (language + ".lproj")
	english = folder.parent / "en.lproj"
	pages = {file.name: Page(file) for file in folder.glob("*.html")}
	require(set(pages) == {file.name for file in english.glob("*.html")}, f"Missing topics in {language}")
	home = pages["index.html"]
	XML.parse(home.path)
	require(home.meta["appletitle"] == IDENTIFIER, f"Wrong Help identifier for {language}")
	require(home.title == plist(folder / "InfoPlist.strings")["HPDBookTitle"], f"Wrong title for {language}")
	require((folder / "help.css").read_bytes() == (english / "help.css").read_bytes(), "Help CSS differs")
	for name, page in pages.items():
		source = Page(english / name)
		require(page.anchors == source.anchors and set(page.links) == set(source.links), f"Navigation differs in {page.path}")
		text = page.path.read_text()
		require(f'lang="{language}"' in text, f"Missing language in {page.path}")
		if name != "index.html":
			subprocess.run(["/usr/bin/xmllint", "--html", "--noout", "--nonet", page.path], check=True)
		if name == "ebraille.html":
			require('](map.svg "tactile")' in text, f"Incorrect tactile example in {language}")
	check_index(folder / "ghostWriter.cshelpindex", pages)


def main():
	parser = argparse.ArgumentParser(description=__doc__)
	parser.add_argument("apps", nargs="*", type=Path)
	parser.add_argument("--review", choices=LANGUAGES, help="Print pending review items as JSON")
	options = parser.parse_args()
	catalog = json.loads((APP / "Localizable.xcstrings").read_text())["strings"]
	reviewed = json.loads((ROOT / "Documentation/iOS reviewed wording.json").read_text())
	welcome = (APP / "en.lproj" / WELCOME).read_text()
	for language in LANGUAGES:
		if options.review and options.review != language:
			continue
		values = {}
		pending = []
		for key, item in catalog.items():
			localizations = item["localizations"]
			original = localizations.get("en", {}).get("stringUnit", {}).get("value", key)
			unit = localizations[language]["stringUnit"]
			text = unit["value"]
			require(text.strip() and unit["state"] == "translated", f"Missing {language} translation for {key}")
			require(arguments(original) == arguments(text), f"Incorrect arguments in {language} for {key}")
			require(text.count("\n") == original.count("\n"), f"Check line breaks in {language} for {key}")
			if language == "de-CH":
				require("ß" not in text, f"Check Swiss spelling for {key}")
			for token in ('"tactile"', "[^source]", "https://example.com/image.jpg", "~~~swift"):
				require(text.count(token) == original.count(token), f"Check {token} for {language} in {key}")
			values[key] = text
			if reviewed.get(language, {}).get(key) != sha256(text.encode()).hexdigest():
				pending.append({"key": key, "english": original, language: text})
		if options.review:
			print(json.dumps(pending, ensure_ascii=False, indent="\t"))
			continue
		check_book(language)
		folder = language + ".lproj"
		sample = (APP / folder / WELCOME).read_text()
		require(sample.startswith("# ") and sample.count("\n## ") == welcome.count("\n## "), f"Check {folder} welcome text")
		for app in options.apps:
			bundle = app / "Contents/Resources" / folder
			require((bundle / WELCOME).read_text() == sample, f"Incorrect Welcome document in {bundle}")
			require(plist(bundle / "Localizable.strings") == values, f"Compiled translations differ in {bundle}")
		print(f"{language} passed for {len(values)} strings, Welcome and Help. {len(pending)} strings pending review.")


if __name__ == "__main__":
	main()
