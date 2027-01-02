"""Valida os guias locais sem iniciar o Godot ou regravar documentação."""
import csv
import json
import re
import sys
from collections import Counter
from pathlib import Path
from urllib.parse import unquote, urlsplit

if __package__:
    from .gen_achievement_matrix import SAIDA, render
else:
    from gen_achievement_matrix import SAIDA, render

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / "docs"
CATEGORIES = {"Jogos de mesa": "board", "Cartas": "cards",
              "Treine seu cérebro": "training", "Cassino simulado": "casino"}


def read(path):
    return path.read_text(encoding="utf-8")


def check_links(errors):
    pages = [ROOT / name for name in ("README.md", "PENDENTE.md", "PRIVACY_POLICY.md", "CHANGELOG.md")]
    pages.extend(sorted(DOCS.rglob("*.md")))
    count = 0
    for page in pages:
        fence = False
        for number, line in enumerate(read(page).splitlines(), 1):
            if line.lstrip().startswith(("```", "~~~")):
                fence = not fence
            if fence:
                continue
            for raw in re.findall(r"\]\(([^)\s]+)\)", line):
                url = urlsplit(raw)
                if url.scheme or url.netloc:
                    continue
                count += 1
                target = page.parent / unquote(url.path) if url.path else page
                where = f"{page.relative_to(ROOT)}:{number}"
                if not target.exists():
                    errors.append(f"{where} — destino ausente {raw}")
                elif url.fragment and target.suffix == ".md":
                    headings = re.findall(r"^#{1,6} +(.+)$", read(target), re.M)
                    anchors = {re.sub(r"[^\w -]", "", h.lower()).replace(" ", "-")
                               for h in headings}
                    if unquote(url.fragment) not in anchors:
                        errors.append(f"{where} — seção ausente {raw}")
    print(f"{len(pages)} documentos e {count} links locais")


def check_catalog(errors):
    source = read(ROOT / "core/configs/GameCatalog.gd")
    games = {}
    counts = Counter()
    rooms = 0
    # Cada entrada encadeia create(), tagged() e, se houver sala, networked().
    entries = source.split("GameDefinition.create(")[1:]
    for entry in entries:
        scene = re.search(r'"res://(games/(\w+)/[^"]+\.tscn)",\s*&"(\w+)"', entry)
        if not scene:
            errors.append(f"Definição de jogo não reconhecida {entry[:60]}")
            continue
        path, key, category = scene.groups()
        if key in games or not (ROOT / path).is_file():
            errors.append(f"Jogo repetido ou cena ausente em {path}")
        net = re.search(r"\.networked\(([^)]*)\)", entry.split("]")[0])
        seats = "—"
        if net:
            rooms += 1
            args = [arg.strip() for arg in net[1].split(",")]
            seats = "2" if not args[0] else "–".join(dict.fromkeys(args[:2]))
        games[key] = (category, seats)
        counts[category] += 1

    documented = set()
    titles = {}
    section = ""
    for line in read(DOCS / "CATALOGO_JOGOS.md").splitlines():
        if line.startswith("## "):
            section = CATEGORIES.get(line[3:], "")
        row = re.match(r"\| \[(.+?)\]\(\.\./games/(\w+)/\) \| ([^|]+) \|", line)
        if not row:
            continue
        title, key, seats = row.groups()
        titles[title] = key
        if key in documented or key not in games:
            errors.append(f"Jogo ausente no código ou repetido na tabela — {key}")
        elif games[key][0] != section or (section != "casino" and games[key][1] != seats):
            errors.append(f"Categoria ou sala divergente em {key}, esperado {games[key]}")
        documented.add(key)
    if not games or games.keys() - documented:
        errors.append(f"Revise o catálogo. Jogos sem linha {sorted(games.keys() - documented)}")
    qa = read(DOCS / "gameplay/PROMPT_REVISAO_LAYOUT_UX.md")
    entries = re.findall(r"^\| `(\w+)` \|", qa, re.M)
    scenarios = set(entries)
    if len(entries) != len(scenarios):
        errors.append("Jogo repetido no roteiro de QA")
    if games.keys() != scenarios:
        errors.append(f"Diferenças no roteiro de QA {sorted(games.keys() ^ scenarios)}")
    check_training(errors, titles)
    print(f"{len(games)} jogos, {rooms} com sala, {dict(counts)}")


def check_training(errors, titles):
    service = read(ROOT / "core/services/GamificationManager.gd")
    declaration = re.search(r"const\s+TRAINING_GAMES\s*:?=\s*\[([^]]*)\]", service)
    expected = re.findall(r'"(\w+)"', declaration[1]) if declaration else []
    guide = read(DOCS / "GAMIFICACAO.md")
    section = guide.partition("## Treine seu cérebro\n")[2].split("\n## ", 1)[0]
    # A primeira coluna usa os nomes do catálogo e pode apontar para um guia próprio.
    labels = [name for cell in re.findall(r"^\| ([^|\n]+) \|", section, re.M)
              for name in re.findall(r"\[([^]]+)\]\(", cell)]
    actual = [titles.get(name, name) for name in labels]
    if not expected or Counter(actual) != Counter(expected):
        errors.append(f"Revise os jogos de treino em GAMIFICACAO.md. "
                      f"Esperados {sorted(expected)}, encontrados {sorted(actual)}")


def check_progress(errors):
    configs = ROOT / "core/configs"
    quests = json.loads(read(configs / "quests.json"))
    goals = [(q["id"], q["type"], str(q["target"]), str(q["xp"]), cycle, q.get("category", "—"))
             for group, cycle in (("daily", "Diária"), ("weekly", "Semanal"))
             for q in quests[group]]
    rows = re.findall(
        r"^\| `(\w+)` \| `(\w+)` [^|]+ \| (\d+) \| (\d+) \| ([^|]+) \| ([^|]+) \|$",
        read(DOCS / "google-play/quests.md"), re.M)
    expected, actual = Counter(goals), Counter(rows)
    if expected != actual:
        errors.append(f"Revise a tabela de missões. Faltam {list((expected - actual).elements())}, "
                      f"sobram {list((actual - expected).elements())}")
    matrix, total, pending = render()
    if read(Path(SAIDA)) != matrix:
        errors.append("Matriz divergente. Execute python3 tools/gen_achievement_matrix.py")
    print(f"{len(goals)} missões, {total} conquistas e {pending} IDs de conquistas pendentes")


def check_play_games(errors):
    configs = ROOT / "core/configs"
    services = ROOT / "core/services"
    ids = json.loads(read(configs / "play_games_ids.json"))
    achievements = json.loads(read(configs / "achievements.json"))["achievements"]
    rules = {a["id"]: a["rule"] for a in achievements}
    sources = "\n".join(read(path) for path in services.glob("*.gd"))
    events = set(re.findall(r'submit_event\(\s*"(EV_\w+)"', sources))
    boards = set(re.findall(r'submit_score\(\s*"(LB_\w+)"', sources))
    boards.update(re.findall(r'"key":\s*"(LB_\w+)"', read(services / "LeaderboardSync.gd")))
    for group, expected in (("achievements", set(rules)), ("leaderboards", boards), ("events", events)):
        difference = expected ^ ids[group].keys()
        if difference:
            errors.append(f"play_games_ids.json — divergência em {group} {sorted(difference)}")

    google = DOCS / "google-play"
    csv_rows = csv.DictReader(read(google / "game-stats/PlayerGameEvent.csv").splitlines())
    symbols = [row["Event ID"] for row in csv_rows]
    pairs = re.findall(r"^\| `(EV_\w+)` \| `(event_\w+)` \|", read(google / "game-stats-schema.md"), re.M)
    if (sorted(key for key, _ in pairs) != sorted(events) or len(symbols) != len(set(symbols))
            or sorted(name for _, name in pairs) != sorted(symbols)):
        errors.append("Revise os eventos em game-stats-schema.md e PlayerGameEvent.csv")

    translations = csv.DictReader(read(ROOT / "core/i18n/translations.csv").splitlines())
    texts = {row["id"]: row for row in translations}
    # Essas metas são fixas mesmo quando o catálogo cresce.
    for key in ("ACH_EXPLORER_ALL", "ACH_RULES_READER"):
        target = str(rules[key]["target"])
        for language in ("pt_BR", "en", "es"):
            description = texts.get(key + "_DESC", {}).get(language) or ""
            if (re.findall(r"\d+", description) != [target]
                    or re.search(r"\b(todos|all|los \d+ juegos)\b", description, re.I)):
                errors.append(f"translations.csv — {key}_DESC em {language} deve indicar "
                              f"a meta fixa de {target} jogos diferentes")
    for group in ("leaderboards", "events"):
        pending = sum(not value for value in ids[group].values())
        print(f"{group} — {pending} de {len(ids[group])} IDs pendentes")


def main():
    errors = []
    check_links(errors)
    check_catalog(errors)
    check_progress(errors)
    check_play_games(errors)
    for error in errors:
        print(error, file=sys.stderr)
    return int(bool(errors))


if __name__ == "__main__":
    sys.exit(main())
