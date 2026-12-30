"""Check the source book and the actual app bundles passed on the command line."""
from html.parser import HTMLParser
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import xml.etree.ElementTree as XML

ROOT = Path(__file__).resolve().parents[1] / "ghostWriterMac"
BOOK = "ghostWriter.help"
TITLE = "ghostWriter Markdown Help"
IDENTIFIER = "com.marconius.ghostwriter.help"
SOURCE = ROOT / "ghostWriterMac" / "Resources" / BOOK


def require(condition, message):
	if not condition:
		raise ValueError(message)


def plist(path):
	return plistlib.loads(subprocess.check_output(["/usr/bin/plutil", "-convert", "xml1", "-o", "-", path]))


class Page(HTMLParser):
	def __init__(self, path):
		super().__init__()
		self.path = path
		self.meta = {}
		self.anchors = []
		self.links = []
		self.headings = []
		self.title = ""
		self.in_title = False
		self.feed(path.read_text(encoding="utf-8"))
		self.close()
		require(self.title and self.meta.get("description") and self.meta.get("keywords"), f"Missing search metadata in {path}")
		require(self.anchors and self.headings[:1] == [1] and self.headings.count(1) == 1, f"Missing anchor or incorrect title hierarchy in {path}")
		require(self.links and "help.css" in self.links, f"Missing stylesheet in {path}")

	def handle_starttag(self, tag, attributes):
		attrs = dict(attributes)
		if tag == "title":
			self.in_title = True
		if tag == "meta" and "name" in attrs:
			name = attrs["name"].lower()
			require(name not in self.meta, f"Repeated {name} in {self.path}")
			self.meta[name] = attrs["content"]
		if tag == "a" and "name" in attrs:
			require(attrs["name"] == attrs.get("id", attrs["name"]), f"Mismatched anchor in {self.path}")
			self.anchors.append(attrs["name"])
		if re.fullmatch("h[1-6]", tag):
			level = int(tag[1])
			require(not self.headings or level <= self.headings[-1] + 1, f"Skipped heading in {self.path}")
			self.headings.append(level)
		for key in ("href", "src"):
			if key in attrs:
				self.links.append(attrs[key])

	def handle_data(self, text):
		if self.in_title:
			self.title += text

	def handle_endtag(self, tag):
		if tag == "title":
			self.in_title = False


def check_index(index, pages):
	def inspect(*options):
		return subprocess.check_output(["/usr/bin/hiutil", "-I", "corespotlight", *options, "-f", index])

	listing = inspect("-F", "-v").decode()
	terms = inspect("-T").decode()
	anchors = plistlib.loads(inspect("-D"))
	expected = {}
	for name, page in pages.items():
		# hiutil lists each page by its first named anchor, including for secondary anchor lookups.
		destination = f"/{name}#{page.anchors[0]}"
		require(destination in listing.splitlines(), f"Unindexed page {name}")
		record = listing.split(destination, 1)[1].split("\n/", 1)[0]
		require(page.title in record and page.meta["description"] in record, f"Stale search description for {name}")
		require(destination in terms.splitlines(), f"Missing keyword record for {name}")
		keywords = {line.strip() for line in terms.split(destination, 1)[1].split("\n/", 1)[0].splitlines()}
		for term in page.meta["keywords"].split(","):
			require(term.strip() in keywords, f"Missing keyword {term} in {name}")
		for anchor in page.anchors:
			require(anchor not in expected, f"Duplicate anchor {anchor}")
			expected[anchor] = [destination]
	require(anchors == expected, f"Stale or incomplete anchor dictionary in {index}")


def check_colors(css):
	def luminance(value):
		channels = [int(value[i:i + 2], 16) / 255 for i in (0, 2, 4)]
		linear = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in channels]
		return sum(c * weight for c, weight in zip(linear, (0.2126, 0.7152, 0.0722)))

	palettes = re.findall(r":root\s*\{([^}]+)\}", css)
	require(len(palettes) == 4, "Expected light and dark palettes with both contrast settings")
	ratios = []
	for palette in palettes:
		colors = {name: luminance(value) for name, value in re.findall(r"--(\w+): #([0-9a-fA-F]{6});", palette)}
		for foreground, background in (("text", "page"), ("text", "code"), ("heading", "page"), ("link", "page"), ("focus", "page")):
			a, b = sorted((colors[foreground], colors[background]))
			ratio = (b + 0.05) / (a + 0.05)
			require(ratio >= (3 if foreground == "focus" else 4.5), f"Low {foreground} contrast on {background}")
			ratios.append(ratio)
	print(f"Help contrast passed for {len(ratios)} pairs, minimum {min(ratios):.2f}:1")


def check(app=None):
	contents = app / "Contents" if app else ROOT
	parent = plist(contents / "Info.plist")
	require(parent["CFBundleHelpBookFolder"] == BOOK and parent["CFBundleHelpBookName"] == IDENTIFIER, "Incorrect app Help registration")
	book = contents / "Resources" / BOOK if app else SOURCE
	info = plist(book / "Contents/Info.plist")
	for key, value in {
		"CFBundleIdentifier": IDENTIFIER, "CFBundlePackageType": "BNDL", "CFBundleSignature": "hbwr",
		"CFBundleDevelopmentRegion": "en", "HPDBookType": "3", "HPDBookTitle": TITLE,
		"HPDBookAccessPath": "index.html", "HPDBookIndexPath": "ghostWriter.cshelpindex",
		"HPDBookIconPath": "shrd/ghostWriter.png"
	}.items():
		require(info[key] == value, f"Unexpected {key} in {book}")
	require(info["CFBundleVersion"] and info["CFBundleShortVersionString"], "Missing Help version")
	resources = book / "Contents/Resources"
	folder = resources / "en.lproj"
	require(plist(folder / "InfoPlist.strings")["HPDBookTitle"] == TITLE, "Wrong localized Help title")
	icon = resources / info["HPDBookIconPath"]
	require(icon.read_bytes().startswith(b"\x89PNG\r\n\x1a\n"), "Missing PNG icon")
	pages = {path.name: Page(path) for path in folder.glob("*.html")}
	home = pages[info["HPDBookAccessPath"]]
	XML.parse(home.path)
	require(home.title == TITLE and home.meta.get("appletitle") == IDENTIFIER, "Incorrect Help home page")
	require([p for p in pages.values() if "appletitle" in p.meta] == [home], "Multiple AppleTitle pages")
	topics = (
		"getting-started", "writing-and-editing", "documents", "import", "images-and-links",
		"reading-and-appearance", "styler", "export", "presentations", "compilations",
		"brf", "ebraille", "accessibility", "keyboard-shortcuts"
	)
	require(home.headings == [1] + [2] * 7, "Expected seven Help sections")
	for slug in topics:
		require(f"{slug}.html" in pages, f"Missing Help topic {slug}")
	for topic in pages.keys() - {home.path.name}:
		require(topic in home.links and home.path.name in pages[topic].links,
			f"Missing navigation between the Help home page and {topic}")
	writing = pages["writing-and-editing.html"]
	require(writing.path.name in pages["getting-started.html"].links, "Missing link to Writing and Editing")
	for page in pages.values():
		for link in page.links:
			name, _, anchor = link.partition("#")
			target = (folder / name).resolve() if name else page.path
			require(target.is_file() and resources in target.parents, f"Invalid Help link {link}")
			if anchor:
				require(anchor in pages[target.name].anchors, f"Missing destination {link}")
	check_index(folder / info["HPDBookIndexPath"], pages)
	if app:
		for source in SOURCE.rglob("*"):
			if source.is_file() and not source.name.startswith("."):
				target = book / source.relative_to(SOURCE)
				if source.suffix in (".strings", ".plist"):
					require(plist(source) == plist(target), f"Packaged metadata differs in {target}")
				else:
					require(source.read_bytes() == target.read_bytes(), f"Packaged resource differs in {target}")
	else:
		check_colors((folder / "help.css").read_text(encoding="utf-8"))
	print(f"{book}: registration, resources, links, {len(pages)} indexed pages and {sum(len(p.anchors) for p in pages.values())} anchors passed")


if __name__ == "__main__":
	check()
	for argument in sys.argv[1:]:
		check(Path(argument).resolve())
