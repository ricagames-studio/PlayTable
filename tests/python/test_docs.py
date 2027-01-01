"""Simula divergências em memória para exercitar o verificador do CI."""
import io
import re
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest.mock import patch

from tools import check_docs


class DocumentationTests(unittest.TestCase):
    def assert_rejected(self, path, change, message):
        target = check_docs.ROOT / path
        read = check_docs.read
        original = read(target)
        changed = change(original)
        self.assertNotEqual(original, changed, f"Simulação sem efeito em {path}")

        def simulate(file):
            return changed if file == target else read(file)

        errors = io.StringIO()
        with patch.object(check_docs, "read", simulate), redirect_stdout(io.StringIO()), redirect_stderr(errors):
            self.assertEqual(check_docs.main(), 1)
        self.assertIn(message, errors.getvalue())

    def test_link_e_ancora(self):
        for url, message in (("ausente-ci.md", "destino ausente"), ("#ausente-ci", "seção ausente")):
            with self.subTest(url=url):
                self.assert_rejected("README.md", lambda text: text + f"\n[teste]({url})\n", message)

    def test_jogo_sem_linha_no_catalogo(self):
        self.assert_rejected("docs/CATALOGO_JOGOS.md",
                             lambda text: text.replace("../games/caca_palavras/", "../games/"),
                             "Jogos sem linha")

    def test_jogo_sem_cenario_de_qa(self):
        self.assert_rejected("docs/gameplay/PROMPT_REVISAO_LAYOUT_UX.md",
                             lambda text: text.replace("| `caca_palavras` |", "| `outro` |"),
                             "roteiro de QA")

    def test_jogo_ausente_na_tabela_de_treino(self):
        self.assert_rejected("docs/GAMIFICACAO.md",
                             lambda text: text.replace("[Giro de Palavras]", "[Outro jogo]"),
                             "jogos de treino")

    def test_missao_com_xp_divergente(self):
        self.assert_rejected("docs/google-play/quests.md",
                             lambda text: re.sub(r"\d+ \| Diária", "999999 | Diária", text, count=1),
                             "tabela de missões")

    def test_matriz_desatualizada(self):
        self.assert_rejected("docs/google-play/achievement-matrix.md",
                             lambda text: text + "desatualizada", "Matriz divergente")

    def test_chave_de_placar_ausente(self):
        self.assert_rejected("core/configs/play_games_ids.json",
                             lambda text: text.replace("LB_NUMBER_PATH_SCORE", "LB_OUTRO"),
                             "LB_NUMBER_PATH_SCORE")

    def test_evento_sem_correspondencia_no_csv(self):
        self.assert_rejected("docs/google-play/game-stats/PlayerGameEvent.csv",
                             lambda text: text.replace("event_level_up", "event_other"),
                             "PlayerGameEvent.csv")

    def test_descricao_de_conquista_com_meta_antiga(self):
        self.assert_rejected("core/i18n/translations.csv",
                             lambda text: re.sub(r'("ACH_EXPLORER_ALL_DESC","[^"]*",")[^"]*',
                                                 r'\g<1>Play 999999 different games.', text),
                             "ACH_EXPLORER_ALL_DESC em en")

    def test_meta_fixa_nao_promete_catalogo_inteiro(self):
        self.assert_rejected("core/i18n/translations.csv",
                             lambda text: text.replace('"ACH_EXPLORER_ALL_DESC","',
                                                       '"ACH_EXPLORER_ALL_DESC","Todos '),
                             "ACH_EXPLORER_ALL_DESC em pt_BR")
