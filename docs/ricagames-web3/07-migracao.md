# 07 · Migração de contas existentes

[← 6](06-recuperacao.md) · [Índice](README.md) · [Avançar para 8 →](08-dados.md)

**Ponto de partida.** O código local em 02/01/2027 tem mecanismos com finalidades diferentes. Os experimentos precisam identificar exatamente quais revisões e mudanças locais contêm cada comportamento.

| Origem | Evidência observada | Tratamento proposto |
|---|---|---|
| [Amigos](../../core/services/FriendsService.gd) | Credencial no aparelho, conta e relações no RicaGames. Um erro 401 chama a limpeza local. | Provar posse pela sessão antiga. Preservar ID, código, pedidos, bloqueios e histórico. Separar sessão vencida de exclusão antes da mudança. |
| [Perfil](../../core/services/PlayerProfile.gd) e [sincronização](../../core/save/CloudSaveSync.gd) | Caminho Android pelo Play Games. A sincronização antiga sai cedo quando o perfil é controlado pelo servidor. | Identificar a origem de cada campo. Não tratar o snapshot Android como cópia universal ou prova de XP oficial. |
| [Carteira PT](../../core/services/WalletService.gd) e [conexão](../../core/services/CasinoConnection.gd) | Credencial da instalação e revisões próprias. A resposta também pode trazer progresso validado. | Confirmar a instalação e preservar a revisão reconhecida. Duas carteiras com saldo exigem análise separada. |
| [Campeonatos](../../core/services/ChampionshipService.gd) | A integração local utiliza a conta de Amigos. | Manter referência às inscrições e resultados. Não criar um segundo participante ao adicionar login. |
| Lojas | A porta de identidade de `jogos-core` cuida de conquistas e placares. | Manter o vínculo por plataforma independente do login global. |

## Associação voluntária

1. Inventariar o perfil local, o ID existente de Amigos, a última revisão verificada e os dados ainda sem sincronização. Exibir resumo sem credenciais.
2. Autenticar a conta de destino e validar separadamente cada vínculo legado. Um código público de amizade não prova titularidade.
3. Mostrar o que será preservado, o que ficará separado e o que exige revisão. Se a pessoa cancelar, não alterar a instalação anterior.
4. Confirmar cada vínculo uma única vez, com retomada por etapa. Uma instalação não pode ser reivindicada simultaneamente por duas contas.
5. Em aparelho limpo, ler o perfil remoto antes de enviar qualquer estado. Comparar relações, fases e revisão oficial. Só aposentar a credencial antiga quando a nova leitura e a recuperação forem confirmadas.

## Conflitos

**Exemplo.** Uma pessoa tem fase 85 sincronizada e fase 91 em um visitante. Oferecer manter os dois perfis ou importar progresso casual compatível com prévia. Resultados oficiais exigem origem validada. Não somar saldos, reproduzir bônus ou eleger o maior valor de PT.

Se o dispositivo antigo se perdeu antes do vínculo, recuperar somente o que tiver origem recuperável. Não prometer restaurar a carteira identificada exclusivamente por instalação.

**Aceite.** Repetir uma migração interrompida sem duplicar cadastro, inscrição ou prêmio. Trocar entre duas contas offline no mesmo aparelho sem enviar a fila de uma para a outra. Recuar a versão do cliente sem reativar credenciais revogadas.
