"""Read-only TV inventory. Compare actual addon copies with their declared source."""
import argparse
import json
from pathlib import Path
import re
import subprocess


ROOT = Path(__file__).resolve().parents[1]
LIB = ROOT.parent / "jogos-core"
ADDON = Path("addons/jogos_core")
CONSUMERS = ("PlayTable", "volta/apps/mobile", "Woof Honey", "the-war-for-survival/client", "CampanhaPrototype")
ALIASES = {"solitario": "resta-um", "memoria": "jogo-da-memoria",
           "hanoi": "torre-de-hanoi", "paciencia": "paciencia-klondike"}
HIDDEN = set(("domino batalha_naval memoria unolike poker truco_paulista truco_mineiro "
              "fodinha buraco cacheta pife sete_e_meio blackjack dados_blefe purrinha stop "
              "campo_minado sudoku caca_palavras palavras_cruzadas caminho_numerico paciencia paciencia_spider onde_esta_as").split())


def git(repo, *args, data=None):
    return subprocess.run(["git", "-C", str(repo), *args], input=data, check=True,
                          stdout=subprocess.PIPE).stdout.decode().strip()


def compare(consumer):
    path = ROOT.parent / consumer
    rev = (path / ".jogos_core_version").read_text().strip()
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", rev):
        raise ValueError("Invalid addon revision")
    expected = {}
    for line in git(LIB, "ls-tree", "-r", rev, "--", str(ADDON)).splitlines():
        entry, name = line.split("\t", 1)
        expected[name] = entry.split()[2]
    files = sorted(str(f.relative_to(path)) for f in (path / ADDON).rglob("*")
                   if f.is_file() and not f.is_symlink() and not f.name.startswith("."))
    absolute = (str(path / name) for name in files)
    digests = git(path, "hash-object", "--stdin-paths", data=("\n".join(absolute) + "\n").encode())
    actual = dict(zip(files, digests.splitlines(), strict=True))
    return {"game": consumer, "revision": git(path, "rev-parse", "--short", "HEAD"),
            "addon": rev, "added": sorted(actual.keys() - expected.keys()),
            "missing": sorted(expected.keys() - actual.keys()),
            "changed": sorted(f for f in expected.keys() & actual.keys() if expected[f] != actual[f])}


def catalog(content):
    # The PHP seeder is only a historical mapping, never evidence of a live page.
    seed = (ROOT.parent / "RicaGames/database/seeders/GameSeeder.php").read_text()
    known = set(re.findall(r"'slug'\s*=>\s*'([^']+)'", seed))
    entries = re.findall(r'GameDefinition\.create\([^\n]*res://games/(\w+)/[^\n]*&"(\w+)"[^\n]*\n([^\n]*)', content)
    games = []
    for key, category, config in entries:
        slug = ALIASES.get(key, key.replace("_", "-"))
        network = ".networked(" in config
        casino = category == "casino"
        games.append({"id": "playtable/" + key, "slug": slug, "in_seeder": slug in known,
                      "network": network, "source": "separate" if casino else "host" if network else "local",
                      "visibility": "private" if casino else "filtered" if key in HIDDEN else "board"})
    if not games or any(len({g[k] for g in games}) != len(games) for k in ("id", "slug")):
        raise ValueError("Empty or ambiguous TV catalog")
    return games


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ref", help="Read catalog from a local Git ref instead of disk")
    args = parser.parse_args()
    source = "core/configs/GameCatalog.gd"
    text = git(ROOT, "show", "--end-of-options", f"{args.ref}:{source}") if args.ref else (ROOT / source).read_text()
    games = catalog(text)
    print(json.dumps({"copies": [compare(c) for c in CONSUMERS], "count": len(games),
                      "network": sum(g["network"] for g in games), "games": games}, ensure_ascii=False))
