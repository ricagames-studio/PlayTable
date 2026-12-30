# PlayTable · Dados, recursos e distribuição

[Índice](INDEX.md) · [Política de privacidade](../PRIVACY_POLICY.md) · [Licença do repositório](../LICENSE)

Este guia orienta a revisão técnica do produto. A política publicada e os termos de cada recurso precisam ser conferidos antes de distribuir uma versão.

## Quais dados participam de cada recurso

Os clássicos permitem jogar sem conta web. O produto atual dispensa publicidade e compra de moedas. Há recursos opcionais de rede e cada um tem finalidade própria.

| Recurso | Estado e limites |
|---|---|
| [Jogo e progresso](GAMIFICACAO.md) | Configurações, retomada, histórico, apelido e conquistas ficam no aparelho. [Play Games](google-play/play-console-checklist.md) depende da integração e das chaves configuradas. |
| [Salas](server/salas.md) | Na rede local o anfitrião coordena a mesa. Pela internet o serviço ordena ações e mantém a sala em memória. |
| [Amigos](server/amigos.md) | Ativação opcional com nome gerado, convites e bloqueios. A conta de Amigos tem fluxo de exclusão próprio. |
| [Cassino simulado](server/cassino-instalacoes.md) | A instalação pode sincronizar aceite, atividade e movimentações virtuais com o serviço. Remover dados locais não equivale a apagar registros do servidor. |
| [TV, conta web e apostas reais](ESTAGIOS_E_ROADMAP.md) | Propostas. Antes de lançar, detalhar dados expostos, finalidade, acesso, retenção, revogação e exclusão por recurso. |

## Arte, marcas e licenças

- Usar identidade, textos e artes próprios. Registrar a origem, autorização, atribuição e arquivo de procedência dos recursos incorporados.
- Conferir [áudio](../core/audio/AUDIO_LICENSES.md), [fontes](../shared/assets/fonts/README.md) e recursos externos separadamente da licença do código.
- Revisar nomes, capturas de loja e uso de marcas antes da publicação. A referência a um jogo conhecido não documenta direitos de distribuição de seus materiais.

## Revisão de distribuição

1. Registrar revisão de código, versão, pacote, plataforma e territórios avaliados. Conferir recursos habilitados no pacote final, inclusive atalhos, convites e comportamento offline.
2. Comparar o tráfego observado com a política de privacidade e as declarações das lojas. Registrar diferenças e encaminhar decisões sobre classificação, público e restrições aos responsáveis por publicação e revisão jurídica.
3. Validar o [pacote Android](google-play/play-console-checklist.md) e os [fluxos físicos de iOS](app-store-connect/physical-device-qa.md). Registrar separadamente teste, envio, análise e publicação.
4. O aceite do aviso do simulador registra a versão do aviso. A futura conta web e um eventual produto com dinheiro real precisam de avaliação independente antes de qualquer habilitação.
