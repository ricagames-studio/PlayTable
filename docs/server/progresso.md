# Progresso oficial do PlayTable

O [motor de progresso](../../rust/src/progress.rs) recebe apenas o veredito da sala. O [motor da carteira](../../rust/src/economy.rs) registra os créditos e o [índice dos placares](../../rust/server/standings.rs) lê o perfil confirmado. Os três fazem parte do mesmo serviço Rust, `casino-server`.

## Caminho de uma partida

1. Na abertura, o app pede `{"action":"profile"}` por HTTPS em `POST /api/v1/casino/sync`. A autorização é a mesma da [carteira](cassino-instalacoes.md). O servidor abre o perfil e devolve um passe assinado com duração de cinco minutos. A identidade vem da credencial de instalação ou do token provisionado.
2. Em `create`, `quick` e `join`, o aplicativo envia o passe em `profile` pelo WebSocket seguro. A sala valida a assinatura e o prazo, impede lugares duplicados para o mesmo perfil e associa a identidade ao participante. A retomada usa o token privado da sala. A resposta pública contém `ranked: true` sem expor as credenciais.
3. Os motores das [28 modalidades](seguranca-partidas.md) calculam o resultado. A sala grava um [recibo privado](../../rust/src/verified.rs) por partida, com ID aleatório, hora UTC, duração e fatos finais por participante. O passe e o recibo usam assinaturas com finalidades distintas. O recibo nunca passa pelo cliente. Participantes ausentes por abandono definitivo ficam de fora e são necessários pelo menos dois perfis elegíveis.
4. O serviço lê a fila quatro vezes por segundo em lotes de até 32 partidas, verifica a assinatura, o jogo, a data e as identidades e separa arquivos inválidos com o sufixo `.invalid`. Cada carteira grava o identificador da partida, o progresso e os créditos num único evento. A confirmação de todas as carteiras libera a remoção do arquivo. Se houver interrupção, o mesmo ID não paga duas vezes. O limite de 20 resultados por minuto e por jogo também persiste recusas.
5. O aplicativo consulta o perfil de novo ao terminar, ao abrir o perfil ou ao renovar o passe. Mostra a resposta completa e preserva preferências locais. O serviço recusa lotes de instalação, provas produzidas pelo aparelho e campos de resultado no pedido. Os saldos já reconhecidos pelo servidor continuam no diário. Nenhum save antigo é promovido a progresso oficial.

## Regras

- Abertura diária, sequência, proteção e retorno após 14 dias usam o dia UTC do servidor. Missões diárias e semanais vêm de [quests.json](../../core/configs/quests.json). A semana começa na segunda-feira.
- A partida concede 50 XP por vitória, 25 por empate e 15 por derrota, com bônus por primeira vitória do dia, sequência e partida perfeita de Memória, Pôquer ou Xadrez. A sala confere também vitórias apertadas no Quatro em Linha e no Xadrez. A conquista do Nim no difícil requer uma IA com dificuldade comprovada e fica fora das salas entre pessoas. Maestria, liga, promoção, temporada, missões e [conquistas](../../core/configs/achievements.json) usam o mesmo perfil. O multiplicador e a temporada vêm da [configuração](../../core/configs/liveops_config.json) incluída na compilação.
- As moedas PT seguem a tabela única `REWARDS`. A Sinuca contabiliza partidas, vitórias, títulos e a melhor sequência do jogador em todas as mesas da Copa. As fichas do Pôquer contam para recorde. Não viram pontos conversíveis. Os seis simuladores com PT mantêm a própria liquidação no servidor, sem gerar uma segunda recompensa de clássico.
- Os placares exibem as dez primeiras entradas e a posição do jogador. Empatados compartilham posição. O servidor classifica por XP, Elo, vitórias totais e por jogo, sequência, fichas do Pôquer e menor número de jogadas em vitória de Memória. O índice é reconstruído dos diários ao iniciar. Só entra quem concluiu uma partida verificada. Os apelidos públicos são pseudônimos.
- Treino, IA, LAN, partidas no editor sem serviço, saves de nuvem, transmissões e eventos avulsos ficam fora do progresso oficial. Conquistas que dependem exclusivamente desses fatos ficam indisponíveis. A apuração de campeonatos reservados continua independente. O placar oficial do PlayTable não importa nem publica placares do Play Games ou Game Center.
- Uma instalação identifica uma credencial. A mesma pessoa ainda pode ter mais de uma instalação. A validação dos lances não detecta combinação de resultados entre participantes.

## Ativação

Publique os dois binários Rust e o aplicativo em conjunto. Mantenha o [registro compartilhado](../../rust/src/catalog.rs) e os JSON de `core/configs` na árvore durante a compilação. Use uma instância escritora do serviço de carteiras. Configure os **dois** processos com as mesmas variáveis em arquivos de ambiente privados do servidor.

| Variável | Valor |
|---|---|
| `PLAYTABLE_PROGRESS_SECRET` | Segredo exclusivo dos serviços, com pelo menos 32 caracteres. Gere 32 bytes aleatórios e codifique em hexadecimal. Mantenha separado das credenciais de métricas, campeonatos e instalações. |
| `PLAYTABLE_RESULTS_DIR` | Caminho absoluto de um diretório privado compartilhado e persistente, por exemplo `/var/lib/playtable-results`. Separe dos diretórios de estado, de logs e das raízes públicas. |

Um parâmetro isolado impede a inicialização. Sem ambos, as salas funcionam para ensaios sem classificação. Pacotes que exigem progresso oficial recusam essas salas. Mantenha HTTPS e WSS, o limite por origem no proxy e credenciais fora dos logs. O aplicativo nunca recebe as variáveis privadas.

Para serviços systemd com usuários distintos, crie o diretório com grupo dedicado `playtable-results`, modo `2770` e herança do grupo. Ambos precisam acessar a fila. Exemplo de complemento para cada unidade, ajustando o caminho ao ambiente.

```ini
[Service]
SupplementaryGroups=playtable-results
ReadWritePaths=/var/lib/playtable-results
UMask=0027
```

Preserve o estado das carteiras e a fila nos backups. Monitore arquivos pendentes e inválidos, erros de gravação e tempo de liquidação. Esvazie a fila e encerre as salas antes de trocar a chave. Um arquivo inválido exige investigação. Não reenvie conteúdo adulterado.

## Validação local

Com os binários de depuração do servidor, extensão e Godot disponíveis, execute `python3 tests/run_progress.py`. O piloto abre dois clientes com credenciais temporárias, joga o catálogo da internet e compara os dois perfis e os rankings. Os testes Rust conferem também rejeição de credenciais, reenvio, adulteração e interrupção durante a liquidação. As suítes de cassino usam o mesmo caminho para obter créditos de teste.
