# Identificação por instalação no PlayTable

A distribuição móvel usa a extensão nativa e o serviço HTTPS de jogos da Rica Soluções. O acesso às mesas dispensa cadastro e configuração. Permanecem o desbloqueio pelas partidas clássicas e o aceite do aviso do simulador. As moedas PT só existem dentro do jogo.

## O que fica no aparelho

A carteira continua no diretório original com sufixo `.wallet`. Sua chave aleatória gera uma credencial exclusiva para a comunicação com o servidor. O aplicativo não envia a chave do diário e não usa identificadores de hardware, publicidade, Play Games ou conta Apple.

O aplicativo obtém o saldo e o [progresso oficial](progresso.md) no serviço Rust. O histórico local e a nuvem não autorizam créditos. Preserve os arquivos da instalação ao investigar falhas de identidade.

Uma atualização que mantém os dados do aplicativo mantém a instalação. Apagar esses dados ou reinstalar sem restaurar a chave pode criar outra identidade. O placar da nuvem não recupera o saldo.

## Primeira sincronização

O aplicativo solicita `profile` no início da sessão, antes mesmo de desbloquear o cassino. O servidor fornece os valores já registrados ou cria um perfil vazio e avalia o acesso diário. Apenas as salas Rust enviam resultados de clássicos ao serviço, pela fila privada. O servidor rejeita `install`, `batch` e `proof` do dispositivo.

As mesas da Roleta Americana e de Dragão x Tigre usam o relógio compartilhado. Na mesa online de Dragão x Tigre, as cartas chegam com o verso para cima entre os segundos 12 e 14. Elas ficam três segundos em repouso com as apostas abertas. No segundo 17, o servidor encerra as edições e registra o par. O cliente vira as cartas no lugar e apresenta o resultado no segundo 20.

## Operação e limites

- A sincronização usa `POST /api/v1/casino/sync` com o esquema de autenticação `Installation`. Preserve o cabeçalho de autorização no proxy e mantenha credenciais fora dos logs. O acesso administrativo permanece separado.
- As instalações usam diretórios `profiles/i-…`. O serviço requer um único escritor por diretório de estado. Mantenha os diários das mesas e das carteiras juntos nos backups.
- O servidor mantém compatibilidade com os perfis técnicos de `devices.json`. O aplicativo distribuído não precisa de variáveis de ambiente. O editor mantém o perfil local e admite um servidor de teste em loopback.
- Uma identidade por instalação não impede o uso de várias credenciais por uma pessoa. A suíte verifica rejeição de relatórios locais, retomada, isolamento e liquidação única. O teste `tests/run_casino_network.py` reúne três instalações automáticas e três perfis legados na mesma mesa de cada jogo, em loopback.
