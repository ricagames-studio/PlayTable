# Google Play Console — o que falta para o Play Games ligar

O código está pronto e vai no APK. O que falta são os **identificadores**, que
só a conta do Play Console gera, e a configuração do lado do Google. Enquanto
os ids estiverem vazios em `core/configs/play_games_ids.json`, o
`PlayGamesManager` não envia nada — de propósito, porque id inventado é
recusado em silêncio pelo servidor e daria a impressão de que a integração
funciona.

Conferir a qualquer momento:

```sh
android/pgs/install.sh --check        # lado Android: plugin, manifesto, permissão
python3 tools/check_docs.py           # confere a matriz e conta IDs pendentes
```

E, de dentro do jogo, `PlayGamesManager.diagnostics()` responde em uma linha:
plugin presente, login, quantos ids mapeados, quantos envios na fila offline.

## Já feito no repositório

- [x] **Plugin Android** — `android/pgs/java/.../PlayTablePGS.java`, contra o PGS v2
- [x] **`APP_ID` no manifesto** — sem essa meta-data o SDK lança exceção na primeira chamada
- [x] **Permissão de internet** — o AAB de release saía sem permissão de rede nenhuma
- [x] **Dependência do SDK** — pela propriedade oficial `-Pplugins_remote_binaries`
- [x] Catálogo de [conquistas](achievement-matrix.md) e avaliação local em [AchievementEngine](../../core/services/AchievementEngine.gd).
- [x] [Mapa de identificadores](../../core/configs/play_games_ids.json) para placares e eventos. Consulte a [correspondência com o CSV](game-stats-schema.md).
- [x] **Saved Games** com merge no conflito
- [x] **Fila offline** persistida, para o que foi feito sem rede chegar depois

## Pendente no Console (manual)

- [ ] **Projeto do Play Games criado** e vinculado a `org.playtable.app`
- [ ] **ID do projeto** copiado para `app_id` em `core/configs/play_games_ids.json`
- [ ] **OAuth 2.0 Client IDs** de debug **e de release**, com o SHA-1 de cada keystore
      — sem o de release o app assinado nunca autentica, e o erro não é claro
- [ ] Conferir cada linha da [matriz](achievement-matrix.md), criar ou localizar a conquista correspondente e registrar o ID real no mapa. Regenerar a matriz com `python3 tools/gen_achievement_matrix.py`.
- [ ] **Conquistas publicadas** depois do teste
- [ ] Conferir os placares do perfil e as [métricas por jogo](../../core/services/LeaderboardSync.gd). Em Campo Minado, Memória, Hanói e Resta Um, o menor valor vence. Em Caça-Palavras e Giro de Palavras, vale o maior placar de uma grade em cada jogo.
- [ ] **5 eventos criados** e publicados
- [ ] **Contas de teste** adicionadas na aba de testes do PGS — antes de publicar, só elas autenticam
- [ ] **Sidekick habilitado** nas Configurações Avançadas de Teste do App Bundle
- [ ] **Trilha interna** com o AAB, para validar login e conquista em aparelho real
- [ ] **Trilha fechada** com testadores externos
- [ ] **Play Points / Play Pass** avaliados (o app não tem anúncio nem compra, o que ajuda no Play Pass)
- [ ] **Level Up** — formulário final, depois de conquistas e placares publicados

## Ordem que funciona

1. Projeto do PGS + `app_id` → `install.sh` → build → o app já autentica.
2. Conquistas no Console → ids no mapa → as conquistas começam a chegar.
3. Placares e eventos → o resto do painel enche.

Não adianta inverter: sem `app_id` o SDK nem inicializa, e sem login nada é
enviado (fica na fila, e sobe quando o login resolver).
