#!/usr/bin/env python3
"""Checks that every text in tr("…") has a Vietnamese version, that none is unused, and lists text that may lack tr()."""
import json, pathlib, re, sys

SOURCE = pathlib.Path(__file__).resolve().parent.parent / "faceid_macos"
LITERAL = r'"((?:[^"\\]|\\.)*)"'
# Debug tools and log messages stay in English.
SKIP = ("FaceLab", "Localization.swift", "FaceUnlockCoordinator.swift", "POCController.swift", "FaceAligner.swift", "FaceEmbedder.swift",
        "LandmarkGeometry", "KeychainManager.swift", "NotchShape.swift")
SHOWN = r'(?:Text|Button|help|accessibilityLabel|title|subtitle|text|caption|warning|message|placeholder|buttonTitle|toolTip|errorMessage|return|\?|:|reason:)'

translations = json.loads((SOURCE / "Resources/vi.json").read_text())
used, suspects = set(), []
for path in sorted(SOURCE.rglob("*.swift")):
    text = "\n".join("" if line.lstrip().startswith("//") else line for line in path.read_text().split("\n"))
    used |= {json.loads(f'"{key}"') for key in re.findall(r'\btr\(\s*' + LITERAL, text)}
    if any(name in str(path) for name in SKIP): continue
    for match in re.finditer(SHOWN + r'[\s(=]*(?:title: |text: )?' + LITERAL, text):
        literal = match.group(1)
        if re.match(r'[A-Z“].*[a-z]|faceid_macos .', literal):
            suspects.append(f"{path.name}:{text[:match.start(1)].count(chr(10)) + 1}: {literal}")

missing, unused = used - translations.keys(), translations.keys() - used
wrong = [key for key, value in translations.items() if key.count("%@") != value.count("%@")]
for title, items in (("No Vietnamese", missing), ("Unused", unused), ("Different number of %@", wrong), ("Maybe not translated", suspects)):
    for item in sorted(items): print(f"{title}: {item!r}")
sys.exit(bool(missing or unused or wrong))
