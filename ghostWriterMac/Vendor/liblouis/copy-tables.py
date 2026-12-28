#!/usr/bin/env python3
"""Copy the supported tables and all include dependencies from a verified release."""
from pathlib import Path
import shutil
import sys

source, destination = (Path(arg).resolve() for arg in sys.argv[1:])
roots = ['en-ueb-g1.ctb', 'en-ueb-g2.ctb', 'en-us-g1.ctb', 'en-us-g2.ctb', 'es-g1.ctb', 'es-g2.ctb',
		'de-g0.utb', 'de-g1.ctb', 'de-g2.ctb', 'nl-NL-g0.utb', 'text_nabcc.dis']
visited = set()

def copy(name):
	if name in visited:
		return
	path = (source / name).resolve()
	if path.parent != source or not path.is_file():
		raise ValueError(f'Invalid table dependency: {name}')
	visited.add(name)
	for line in path.read_text(encoding='utf-8-sig').splitlines():
		parts = line.split()
		if parts and parts[0] == 'include':
			copy(parts[1])
	shutil.copyfile(path, destination / name)

destination.mkdir(parents=True, exist_ok=True)
for root in roots:
	copy(root)
print(f'Copied {len(visited)} tables and dependencies.')
