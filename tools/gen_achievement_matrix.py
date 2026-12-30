#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Gera docs/google-play/achievement-matrix.md a partir do catálogo.

A matriz reúne as regras locais, as traduções e os mapeamentos do Play Games.

Uso: python3 tools/gen_achievement_matrix.py
"""
import csv
import json
import os

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOGO = os.path.join(RAIZ, 'core/configs/achievements.json')
IDS = os.path.join(RAIZ, 'core/configs/play_games_ids.json')
TRADUCOES = os.path.join(RAIZ, 'core/i18n/translations.csv')
SAIDA = os.path.join(RAIZ, 'docs/google-play/achievement-matrix.md')

CAT_PT = {
    "progressao": "Progressão", "habilidade": "Habilidade",
    "exploracao": "Exploração", "persistencia": "Persistência",
    "tabuleiro": "Tabuleiro", "cartas": "Cartas",
    "colecao": "Coleção", "segredos": "Segredos", "social": "Social",
}


def traducoes():
    tr = {}
    with open(TRADUCOES, encoding='utf-8') as f:
        for row in csv.reader(f):
            if row and len(row) >= 2:
                tr[row[0]] = row[1]
    return tr


def tipo_play(a):
    r = a['rule']
    if r['type'] in ('stat', 'level', 'streak', 'distinct_games', 'mastery') \
            and int(r.get('target', 1)) > 1:
        return 'Incremental'
    return 'Oculta' if a.get('hidden') else 'Padrão'


def condicao(a):
    r = a['rule']
    t = r['type']
    return {
        'stat': lambda: "`%s` >= %d" % (r['key'], r['target']),
        'level': lambda: "nível do perfil >= %d" % r['target'],
        'streak': lambda: "sequência diária >= %d" % r['target'],
        'distinct_games': lambda: "%d jogos diferentes" % r['target'],
        'game_win': lambda: "1 vitória em `%s`" % r['game'],
        'flag': lambda: "evento `%s`" % r['key'],
        'mastery': lambda: "maestria >= %d em qualquer jogo" % r['target'],
        'all': lambda: "todas as outras conquistas",
    }.get(t, lambda: t)()


def render():
    tr = traducoes()
    with open(CATALOGO, encoding='utf-8') as f:
        cat = json.load(f)['achievements']
    with open(IDS, encoding='utf-8') as f:
        ids = json.load(f)

    linhas = []
    for a in cat:
        linhas.append("| `%s` | %s | %s | %s | %s | %s | %d | %s |" % (
            a['id'],
            tr.get(a['id'] + '_NAME', a['id']),
            CAT_PT.get(a['cat'], a['cat']),
            tr.get(a['id'] + '_DESC', ''),
            condicao(a),
            tipo_play(a),
            a['xp'],
            "sim" if ids['achievements'].get(a['id']) else "**pendente**",
        ))

    pendentes = sum(1 for a in cat if not ids['achievements'].get(a['id']))
    doc = CABECALHO % (len(cat), pendentes, len(cat), "\n".join(linhas))
    return doc, len(cat), pendentes


def main():
    doc, total, pendentes = render()
    with open(SAIDA, 'w', encoding='utf-8') as f:
        f.write(doc)
    print("Matriz gerada com %d conquistas e %d pendentes de mapeamento" % (total, pendentes))


CABECALHO = """# Matriz de Conquistas (PlayTable)

> Página gerada. Atualize [regras](../../core/configs/achievements.json),
> [traduções](../../core/i18n/translations.csv) ou [IDs](../../core/configs/play_games_ids.json)
> e execute `python3 tools/gen_achievement_matrix.py` na raiz.

O [motor](../../core/services/AchievementEngine.gd) avalia **%d conquistas**.
A coluna **Objetivo** reproduz o texto em português. **Condição no motor** mostra a
regra efetiva. Um alvo de jogos diferentes é fixo, mesmo quando o catálogo cresce.

**Mapeamento externo** · %d pendentes de %d. Um ID preenchido indica configuração
local. Confira o envio e a publicação pelo [roteiro de verificação](play-console-checklist.md).
Conquistas incrementais usam passos absolutos. Veja também [gamificação](../GAMIFICACAO.md).

| ID | Nome | Categoria | Objetivo | Condição no motor | Tipo Google Play | XP | Mapeada |
| -- | ---- | --------- | -------- | ----------------- | ---------------- | -- | ------- |
%s
"""

if __name__ == '__main__':
    main()
