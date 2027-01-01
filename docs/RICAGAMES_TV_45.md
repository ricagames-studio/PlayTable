# RicaGames TV · verificação dos 45 jogos

[Inventário por modalidade](RICAGAMES_TV_JOGOS.md) · [Implantação e clientes](RICAGAMES_TV_PUBLICACAO.md)

## Como assistir

Abra uma partida no PlayTable atualizado e use a opção de TV da mesa. Quem recebe o link abre o navegador no computador, no celular ou numa televisão compatível. A página acompanha as jogadas sem ocupar cadeira. A imagem é uma reconstrução da mesa com os dados visíveis da partida. Não há transmissão de tela, câmera ou microfone.

| Caminho | Quantidade | Quem autoriza | Onde aparece |
|---|---:|---|---|
| Sala de internet | 28 | Cada participante a cada partida | Link e, se todos aceitarem a listagem, catálogo da TV |
| Desafio individual | 10 | Quem joga, no botão de TV da partida | Só por convite |
| Simulação do modo cassino | 7 | Quem joga, nos ajustes da mesa ou no botão do Video Poker | Só por convite |

O endereço de convite pode ser repassado por quem o recebe. A retirada da autorização encerra o acesso. Nos jogos individuais e nas simulações, sair da cena ou suspender o aplicativo encerra a sessão. O limite é de 30 minutos por convite. Uma instalação antiga continua com o comportamento da versão instalada.

## Como chegam as jogadas

- [x] E04–E08. No [publicador de sala](../core/net/TVPublisher.gd), manter o formato original de Quatro em Linha. Nos 27 outros jogos da internet, ler [a vista da mesa](../core/spectator/TVNetworkView.gd) a cada 100 ms quando houver uma fonte autorizada e enviar as mudanças. Na Sinuca, incluir as posições das bolas durante a tacada.
- [x] E08. Reter peças, frotas, cartas e respostas ainda ocultas. No Poker, retirar as fichas do placar e esperar a última distribuição para revelar o que a mesa permite.
- [x] E13. Usar a [projeção individual](../core/spectator/TVSolo.gd) para os dez desafios. Não enviar soluções, anotações ou estoque de cartas fechadas.
- [x] E13. Nas [sete simulações](../core/spectator/TVSimTable.gd), transmitir a posição dos elementos da mesa, os números, símbolos ou faces já revelados e a fase. Não enviar identificação, carteira, valores, seleções ou resultado futuro.
- [x] E13. Fazer o [emissor privado](../core/spectator/TVPrivateSession.gd) enviar as mudanças com pelo menos 150 ms entre envios. A confirmação de atividade ocorre a cada 3 s. Manter a leitura do protocolo antigo de fase.
- [ ] E14–E15. Homologar em aparelhos de TV reais, validar os controles físicos e comprovar a disponibilidade do cliente atualizado em cada canal de distribuição.

Os intervalos medem o envio no aplicativo. A latência vista por quem assiste também depende da rede e da exibição no aparelho. Algumas mesas aguardam a confirmação visual de uma jogada antes de enviá-la. A sala geral de Dados do Blefe e o serviço de mesa dedicado são caminhos diferentes. A cobertura dos 28 jogos vale para a sala geral de internet. Na LAN, o piloto é de Quatro em Linha.

## Repetição local

Compile os binários de desenvolvimento das salas e da TV. No diretório do PlayTable, com Godot, Python com `websockets`, Node e Playwright disponíveis, execute os comandos abaixo. Escolha um arquivo novo para as posições. A gravação recusa um caminho já existente.

```sh
cargo build --locked --manifest-path rust/rooms/Cargo.toml
cargo build --locked --manifest-path ../RicaGames/rust/tv/Cargo.toml
python3 -B tests/spectator/all_games.py --export .gut_report/mesas.json
node tests/spectator/preview45.mjs .gut_report/mesas.json
```

[O teste de contrato](../tests/spectator/all_games.py) compara as chaves das amostras com o catálogo do PlayTable, usa o servidor local, confere os estados, valida os leitores e testa a retirada dos convites. [A verificação no navegador](../tests/spectator/preview45.mjs) monta as mesas com os componentes da TV, percorre as posições e confere os rótulos, o tamanho e a ausência de comandos nas mesas privadas. São amostras de posições, incluindo estados controlados e vetores do jogos-core. Para executar partidas com dois processos do PlayTable, consulte [o piloto de integração](../tests/spectator/pilot.py).

## Sessões do Claude Opus no terminal em 01/01/2027

| Escopo | Sessão | Ponto revisto |
|---|---|---|
| Mesa das simulações | `4c1fec80-a613-42d7-ade2-46a2b6286749` | Instante de revelação e independência do saldo |
| Projeções adicionais | `3cfcbbf0-f059-4ebf-9dfa-24e93381f371` | Movimento, descarte e mãos fechadas |
| Salas | `d6a08ba4-93dc-4af0-9cfc-95f306a5b78c` | Consentimento, seleção da cena e compatibilidade |
| Convites | `e7c33bec-eed9-4a1b-bfe8-db44b1065189` | Integração com a TV, saída e intervalo entre envios |
| Distribuidor | `8f4f60f8-6366-4931-8d84-c10bb14f0d83` | Perfis permitidos, listagem e recusa de dados extras |
| Leitor privado | `fca65666-f260-4cfa-8f2a-3b48794da4f3` | Momento em que o conteúdo aparece e ausência de ações |
| Leitor de mesas | `77991e62-5d9d-40af-87a7-90e6a7beb062` | Registro dos jogos, posições e resoluções |
