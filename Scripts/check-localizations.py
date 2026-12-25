#!/usr/bin/env python3
"""Check app localization keys and placeholders without building the iOS app."""
import json
import re
from pathlib import Path

root = Path(__file__).resolve().parent.parent
app = root / "HappyBirthdayTracker"
catalog = app / "App/AppLocalization.swift"
literal = r'"(?:[^"\\]|\\.)*"'
entries = re.findall(rf"^        ({literal}): ({literal}),?$", catalog.read_text(), re.MULTILINE)
translations = {json.loads(key): json.loads(value) for key, value in entries}
assert len(entries) == len(translations), "Duplicate translation keys"
errors = []
used = {"Family", "Friends"}  # Built-in group names are localized dynamically for display.
for path in app.rglob("*.swift"):
    if path == catalog:
        continue
    for match in re.finditer(rf"\bL\(\s*({literal})", path.read_text()):
        key = json.loads(match[1])
        used.add(key)
        if key not in translations:
            errors.append(f"{path.relative_to(root)}: missing Ukrainian translation: {key}")
for key, value in translations.items():
    if not value.strip():
        errors.append(f"Empty Ukrainian translation: {key}")
    if sorted(re.findall(r"\{\d+\}", key)) != sorted(re.findall(r"\{\d+\}", value)):
        errors.append(f"Mismatched placeholders: {key}")
for key in used - translations.keys():
    errors.append(f"Missing Ukrainian translation: {key}")
if errors:
    raise SystemExit("\n".join(errors))
print(f"Passed: {len(translations)} Ukrainian translations; {len(used)} app keys covered; placeholders match.")
