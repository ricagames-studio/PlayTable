# Publicar as salas online

O serviço `rust/rooms` guarda as salas na memória. O [progresso oficial](../../docs/server/progresso.md#ativação) exige uma fila privada em disco compartilhada com o serviço de carteiras. Configure as duas variáveis e as permissões das unidades antes de iniciar os binários. Fica na máquina de `games.ricasolucoes.com.br`. As salas v1 e o relay foram desligados em 2026-12-24.

## Compilar

Para o Linux x86-64 do servidor, a partir do macOS com `cargo-zigbuild`, ou na própria arquitetura:

```sh
cargo test --manifest-path rust/rooms/Cargo.toml --locked
cargo zigbuild --manifest-path rust/rooms/Cargo.toml --locked --release --target x86_64-unknown-linux-gnu.2.31
shasum -a 256 rust/rooms/target/x86_64-unknown-linux-gnu/release/playtable-rooms
```

O sufixo `.2.31` fixa a glibc mínima, para o executável abrir em um servidor mais antigo que a máquina de compilação. Confira com `ldd --version` no servidor.

## Instalar

1. Copie o executável para `/usr/local/bin/playtable-rooms`, root:root, 0755. Guarde o anterior, se houver.
2. Copie `playtable-rooms.service` para `/etc/systemd/system/`, rode `systemd-analyze verify` nele, `systemctl daemon-reload` e `systemctl enable --now playtable-rooms`.
3. Confira na máquina: `curl -s http://127.0.0.1:8092/health`.
4. Copie `nginx-http.conf` para `/etc/nginx/conf.d/00-playtable-rooms.conf`, `nginx-cloudflare.conf` e `nginx-locations.conf` para `/etc/nginx/snippets/playtable-rooms-cloudflare.conf` e `playtable-rooms.conf`, e inclua o segundo no `server` HTTPS, antes do `location /`. Rode `nginx -t` e recarregue.
5. Confira de fora: `curl -s 'https://games.ricasolucoes.com.br/api/v2/rooms?game=damas'` devolve `{"rooms":[]}`, e `/health` não responde pelo endereço público.
6. Jogue uma partida entre dois aparelhos em redes diferentes, uma delas no 4G, e tire um deles do ar por alguns segundos.

### Endereço do jogador atrás do Cloudflare

Os limites por endereço dependem de `X-Real-IP` trazer o jogador, e não a borda do Cloudflare. `nginx-cloudflare.conf` cuida disso só nos caminhos das salas. As faixas mudam raramente; confira a lista oficial quando atualizar o serviço.

## Atualizar

O modelo de unidade deste diretório reserva `/run/playtable-rooms` em modo 0700. Em um `systemctl restart playtable-rooms`, o processo anterior recebe SIGTERM, avisa os aparelhos com 1012 e entrega as partidas comuns ao sucessor. O novo processo lê e remove o arquivo privado antes de aceitar as conexões. A janela de retorno é de 90 segundos desde a queda de cada cliente. Veja [recuperação das salas](../../docs/server/salas.md#quedas).

Na primeira instalação desta mudança, espere `playing` chegar a zero em `/health`. A versão antiga não entrega as mesas. Repita esse cuidado em mudanças de regras, com campeonatos ativos ou para parar o serviço em definitivo. A entrega não sobrevive a SIGKILL, travamento ou reinício da máquina. Não copie o arquivo para logs, backups ou pastas públicas. Ele contém credenciais de cadeira e dados privados da rodada.

As salas comuns exigem o protocolo 4 no servidor e nos aplicativos. Clientes anteriores recebem `version`. Publique o servidor com suporte a `reopen` antes dos aplicativos que usam a retomada após fechar o processo. O protocolo dos bilhetes assinados de campeonato é independente. Para compilar o serviço, mantenha o pacote Rust pai ao lado de `rust/rooms`. O servidor usa os motores compartilhados com a extensão Godot desativada.

## Reverter

Retire os dois `location`, recarregue o Nginx e pare a unidade. O aplicativo mostra "Servidor online indisponível", e a rede local segue funcionando.
