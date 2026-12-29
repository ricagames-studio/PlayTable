#!/usr/bin/env python3
"""Sincroniza títulos da Apple com o Google Play e valida as descrições locais.

Os textos de cada versão ficam no Fastlane. Este comando nunca os substitui
por modelos de versões antigas. Use --check para conferir sem gravar.
"""
import argparse
from pathlib import Path

FASTLANE_DIR = Path(__file__).resolve().parents[1] / "fastlane/metadata/android"

# Na App Store o espanhol latino-americano usa es-MX.
IOS_LOCALE = {"es-419": "es-MX", "es-US": "es-MX"}


def validate_listing(loc_dir: Path):
    locale = loc_dir.name
    apple_name = FASTLANE_DIR.parent / IOS_LOCALE.get(locale, locale) / "name.txt"
    source = apple_name if apple_name.is_file() else loc_dir / "title.txt"
    title = source.read_text(encoding="utf-8").strip()
    short_desc = (loc_dir / "short_description.txt").read_text(encoding="utf-8").strip()
    full_desc = (loc_dir / "full_description.txt").read_text(encoding="utf-8").strip()

    if not title.startswith("PlayTable") or not short_desc or not full_desc:
        raise ValueError(f"[{locale}] Confira a marca PlayTable e as duas descrições")

    if len(title) > 30:
        raise ValueError(f"[{locale}] Título acima de 30 caracteres ({len(title)}): '{title}'")
    if len(short_desc) > 80:
        raise ValueError(f"[{locale}] Descrição curta acima de 80 caracteres ({len(short_desc)})")
    if len(full_desc) > 4000:
        raise ValueError(f"[{locale}] Descrição acima de 4000 caracteres ({len(full_desc)})")

    print(f"[{locale:6s}] {len(title):2d}/30 | {len(short_desc):2d}/80 | {len(full_desc):4d}/4000 | {title}")
    return title


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Só valida, sem gravar títulos")
    args = parser.parse_args()

    updates = {}
    for folder in sorted(FASTLANE_DIR.iterdir()):
        if folder.is_dir() and not folder.name.startswith("."):
            title = validate_listing(folder)
            path = folder / "title.txt"
            if not path.exists() or path.read_text(encoding="utf-8").strip() != title:
                updates[path] = title

    if updates and args.check:
        raise SystemExit("Títulos divergentes: " + ", ".join(p.parent.name for p in updates))
    for path, title in updates.items():
        path.write_text(title + "\n", encoding="utf-8")
    print(f"Títulos atualizados: {len(updates)}")


if __name__ == "__main__":
    main()
