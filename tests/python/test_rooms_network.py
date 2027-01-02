"""Casos negativos para o verificador dos clientes de sala."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from run_rooms_network import check_reconnect, consistent_verdicts


class RecoveryTests(unittest.TestCase):
    up = {"event": "link", "on": True}
    down = {"event": "link", "on": False}
    cut = {"event": "cut", "plays": 2}
    end = {"event": "round"}

    def test_recupera_a_conexao_na_mesma_rodada(self):
        self.assertIsNone(check_reconnect([self.up, self.cut, self.down, self.up, self.end], 2))

    def test_falta_corte_ou_reconexao(self):
        for notes in (
            [self.up, self.end],
            [self.up, self.down, self.up, self.end],
            [self.cut, self.up, self.end],
            [self.cut, self.down, self.end, self.up],
            [self.down, self.up, self.cut, self.end],
        ):
            with self.subTest(notes=notes):
                self.assertIsNotNone(check_reconnect(notes, 2))

    def test_nao_aceita_corte_em_outra_jogada(self):
        self.assertIsNotNone(check_reconnect([self.cut, self.down, self.up, self.end], 3))


class VerdictTests(unittest.TestCase):
    win, loss, tie = (True, False), (False, False), (False, True)

    def test_duelo(self):
        self.assertTrue(consistent_verdicts("xadrez", [self.win, self.loss]))
        self.assertTrue(consistent_verdicts("xadrez", [self.tie, self.tie]))
        for results in ([self.win, self.win], [self.win, self.tie], [self.loss, self.loss], [self.tie, self.loss]):
            self.assertFalse(consistent_verdicts("xadrez", results))

    def test_duplas(self):
        for game in ("buraco", "truco_paulista", "truco_mineiro"):
            self.assertTrue(consistent_verdicts(game, [self.win, self.loss, self.win, self.loss]))
            self.assertFalse(consistent_verdicts(game, [self.win, self.loss, self.loss, self.win]))

    def test_cadeira_da_maquina(self):
        self.assertTrue(consistent_verdicts("pife", [self.loss] * 3))
        self.assertFalse(consistent_verdicts("pife", [self.loss] * 4))

    def test_batalha_dados_com_tres_cadeiras(self):
        game = "batalha_dados"
        board = {"score": [15, 8, 17]}
        self.assertTrue(consistent_verdicts(game, [self.loss, self.loss], board))
        self.assertTrue(consistent_verdicts(game, [self.loss, self.loss, self.win], board))
        self.assertFalse(consistent_verdicts(game, [self.win, self.loss], board))
        board = {"score": [17, 8, 17]}
        self.assertTrue(consistent_verdicts(game, [self.tie, self.loss], board))
        self.assertFalse(consistent_verdicts(game, [self.loss, self.loss], board))
        self.assertFalse(consistent_verdicts(game, [self.tie, self.loss], {"score": [17, 8]}))

    def test_ludo_com_vitoria_da_quarta_cor(self):
        board = {"pawns": [[32, 32, 32, 9], [31, -1, -1, -1], [-1, 31, 32, 32], [32] * 4]}
        self.assertTrue(consistent_verdicts("ludo", [self.loss] * 2, board))
        self.assertTrue(consistent_verdicts("ludo", [self.loss] * 3 + [self.win], board))
        self.assertFalse(consistent_verdicts("ludo", [self.win, self.loss], board))

    def test_blackjack_contra_banca(self):
        board = {"results": [{"winner": w} for w in ("player", "player", "dealer", "draw")]}
        self.assertTrue(consistent_verdicts("blackjack", [self.win, self.win, self.loss, self.tie], board))
        self.assertFalse(consistent_verdicts("blackjack", [self.loss] * 4, board))
        self.assertFalse(consistent_verdicts("blackjack", [(True, True)] * 4, board))
