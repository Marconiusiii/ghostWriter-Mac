#!/usr/bin/env python3
"""Preview ghostWriter eBraille block positions in cells at a chosen width.

Use --braille for the actual cell lines. The default shows back-translated
text for each block with its first and continuation cell positions.
"""

import argparse
import re
import subprocess
import zipfile
from xml.etree import ElementTree as ET

OPF = "{http://www.idpf.org/2007/opf}"
BLOCKS = {"h1", "h2", "h3", "h4", "h5", "h6", "li", "p", "pre"}
BLANK = "\u2800"


def declarations(body):
	return dict(re.findall(r"([\w-]+)\s*:\s*([^;]+?)\s*(?:;|$)", body))


def parse_css(css):
	"""Read the simple block selectors emitted by EBrailleWriter."""
	rules = {}
	css = re.sub(r"/\*.*?\*/", "", css, flags=re.S)
	for selectors, body in re.findall(r"([^{}]+)\{([^{}]*)\}", css):
		for selector in selectors.split(","):
			rules.setdefault(selector.strip(), {}).update(declarations(body))
	return rules


def cells(value):
	if value == "0":
		return 0
	if not re.fullmatch(r"-?\d+ch", value):
		raise ValueError(f"Expected a whole cell offset, found {value}")
	return int(value[:-2])


def tag(node):
	return node.tag.split("}")[-1]


def blocks(node, rules, offset=0):
	kind = tag(node)
	style = {**rules.get(kind, {}), **declarations(node.get("style", ""))}
	offset += cells(style.get("margin-left", "0")) + cells(style.get("padding-left", "0"))
	if kind in BLOCKS:
		# Keep nested lists and block quotes separate from their parent text.
		text = node.text or ""
		for child in node:
			if tag(child) in ("span", "a", "code"):
				text += "".join(child.itertext())
			elif tag(child) == "br":
				text += "\n"
			text += child.tail or ""
		if text.strip():
			start = offset + cells(style.get("text-indent", "0"))
			yield kind, start, offset, style.get("text-align") == "center", text.strip("\n")
	for child in node:
		yield from blocks(child, rules, offset)


def wrap(text, width, start, runover, centered):
	margin = start
	for remaining in text.replace(" ", BLANK).split("\n"):
		if not remaining:
			yield ""
		while remaining:
			room = width - margin
			if margin < 0 or room < 1:
				raise ValueError("The block margins do not fit this display width")
			cut = len(remaining)
			if cut > room:
				cut = remaining.rfind(BLANK, 0, room + 1)
				if cut <= 0:
					cut = room
			line = remaining[:cut]
			remaining = remaining[cut:].lstrip(BLANK)
			pad = margin + ((room - len(line)) // 2 if centered else 0)
			yield BLANK * pad + line
			margin = runover


def main():
	parser = argparse.ArgumentParser()
	parser.add_argument("file")
	parser.add_argument("--width", type=int, default=40)
	parser.add_argument("--table", default="en-ueb-g2.ctb")
	parser.add_argument("--braille", action="store_true")
	args = parser.parse_args()
	with zipfile.ZipFile(args.file) as archive:
		root = ET.fromstring(archive.read("package.opf"))
		items = root.findall(f".//{OPF}item")
		hrefs = {item.get("id"): item.get("href") for item in items}
		rules = parse_css("\n".join(archive.read(item.get("href")).decode()
			for item in items if item.get("media-type") == "text/css"))
		print(f"Simulating a {args.width}-cell display")
		for ref in root.findall(f".//{OPF}itemref"):
			document = ET.fromstring(archive.read(hrefs[ref.get("idref")]))
			for kind, start, runover, centered, text in blocks(document, rules):
				label = "center" if centered else f"{start + 1}-{runover + 1}"
				lines = list(wrap(text, args.width, start, runover, centered))
				if args.braille:
					for index, line in enumerate(lines):
						print(label if index == 0 else "continue", kind, line, sep="\t")
				else:
					# Translate whole blocks so a line break cannot split a contraction.
					result = subprocess.run(["lou_translate", "-b", f"unicode.dis,{args.table}"],
						input=text, capture_output=True, text=True, check=True)
					print(label, kind, f"{len(lines)} lines", result.stdout.strip(), sep="\t")


if __name__ == "__main__":
	main()
