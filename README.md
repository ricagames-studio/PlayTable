# PlayTable

O PlayTable organiza o catálogo em **Treine seu cérebro**, **Jogos de mesa** e **Cartas**, com acesso separado ao cassino simulado. Os clássicos funcionam offline, sem cadastro obrigatório, anúncios ou compras. Há opções de IA, jogo no mesmo aparelho e salas de rede, conforme a modalidade. A interface está disponível em português, inglês e espanhol.

**[Índice da documentação](docs/INDEX.md)** · [Catálogo e modos](docs/CATALOGO_JOGOS.md) · [Arquitetura](docs/ARQUITETURA_E_STACK.md) · [Planos do produto](docs/ESTAGIOS_E_ROADMAP.md)

## Por onde começar

- **Jogar.** Em **Jogos**, procure uma modalidade e abra sua ficha. No [Caça-Palavras](docs/gameplay/caca-palavras.md) você pode arrastar, tocar nas duas pontas ou disputar a grade com Clara.
- **Giro de Palavras.** Ligue letras para preencher [21.000 cruzadas em português](docs/gameplay/giro-de-palavras.md). Consulte as definições e retome a fase mesmo sem internet.
- **Cruzadinha Express.** Resolva a [cruzadinha de hoje](docs/gameplay/cruzadinha-express.md) ou escolha Futebol, Comida, Cinema ou Brasil. Jogue sozinho ou em dupla no mesmo aparelho.
- **Sinuca e Xadrez.** Consulte os [controles da Sinuca e as regras da Copa](docs/gameplay/sinuca.md) e [como configurar o adversário no Xadrez](docs/gameplay/xadrez.md).
- **Acompanhar o progresso.** Em **Perfil → Resumo → Treine seu cérebro**, veja a meta do dia e os jogos participantes. O [guia de gamificação](docs/GAMIFICACAO.md) explica o que vale treino, XP, maestria, classificação e moedas.
- **Jogar com outras pessoas.** Consulte [salas locais e pela internet](docs/server/salas.md), [Amigos](docs/server/amigos.md) e [jogos sociais](docs/server/jogos-sociais.md).
- **Entender o cassino.** O [simulador](docs/server/cassino.md) usa moedas virtuais sem valor em dinheiro. O acesso exige desbloqueio e aceite do aviso. A [carteira](docs/server/cassino-instalacoes.md) tem histórico próprio.
- **Assistir.** A [RicaGames TV](docs/RICAGAMES_TV_PUBLICACAO.md) funciona pelo navegador, inclusive no celular. Transmitir exige uma versão compatível do PlayTable e a autorização dos participantes.
- **Acompanhar o futuro do produto.** Veja as metas de [qualidade da TV no celular](docs/ESTAGIOS_E_ROADMAP.md#tv-no-celular) e os planos para [login pela web e apostas reais](docs/ESTAGIOS_E_ROADMAP.md#conta-web-e-apostas-reais).

## Executar localmente

Use o Godot indicado em [`.godot-version`](.godot-version), Rust com Cargo, Python 3 e os recursos compartilhados de `Assets/`. Na raiz, confira a versão e compile a extensão.

```sh
scripts/godot_bin.sh --check
scripts/build_casino.sh
```

Abra [project.godot](project.godot) no editor e aguarde a importação. Apesar do nome, `build_casino.sh` compila a extensão compartilhada, também usada pela Sinuca, Caça-Palavras, Xadrez e jogos sociais. Recompile depois de mudar o Rust ou o vocabulário incorporado.

## Conferir a documentação

O job [Documentação](.github/workflows/ci.yml) roda em cada push de branch e pull request. Para reproduzir as verificações na raiz, use Python 3 e Bash.

```sh
python3 tools/check_docs.py
bash scripts/audit_traceability.sh
python3 -m unittest discover -s tests/python -p 'test_docs.py'
```

Ao incluir um jogo, siga o [roteiro de integração](docs/ARQUITETURA_E_STACK.md#como-adicionar-um-jogo) e atualize o catálogo e o roteiro de QA no mesmo PR. O CI também confere links locais, [jogos de treino](docs/GAMIFICACAO.md#treine-seu-cérebro), missões, conquistas e os [mapeamentos do Play Games](docs/google-play/game-stats-schema.md). Se a matriz divergir, rode `python3 tools/gen_achievement_matrix.py` e revise o resultado.

## Testar

```sh
cargo test --locked --manifest-path rust/Cargo.toml --lib
tests/run_gut.sh -gselect=test_word_search
tests/run_gut.sh
```

O [executor da suíte](tests/run_gut.sh) verifica a engine e prepara o GUT. Use `GODOT_BIN` para apontar para a versão fixada. Com o projeto importado e a biblioteca já compilada, `tools/test_only.sh test_word_search test_catalog` roda os testes selecionados em perfis descartáveis. Veja também a [integração contínua](.github/workflows/ci.yml).

## Compilação e distribuição

[Presets Android e iOS](export_presets.cfg) · [APK](build_apk.sh) · [AAB](build_aab.sh) · [iOS e TestFlight](docs/app-store-connect-release.md)

O preset Android cobre ARM de 32 e 64 bits. A assinatura usa credenciais externas ao repositório. Consulte o [histórico](CHANGELOG.md) e confirme o pacote e o canal antes de anunciar disponibilidade.

[Licença MIT](LICENSE) · [Licença e créditos do vocabulário do Giro de Palavras](rust/src/crosswords/CREDITS.md) · [Privacidade](PRIVACY_POLICY.md) · [Diretrizes de distribuição](docs/DIRETRIZES_SEM_ANUNCIOS_E_LEGAIS.md)
