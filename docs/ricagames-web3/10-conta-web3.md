# 10 · Da conta local ao controle em rede

[← 9](09-partidas.md) · [Índice](README.md) · [Avançar para 11 →](11-rede.md)

**Meta.** O jogador pode demonstrar controle da mesma identidade fora do RicaGames, substituir um método comprometido e continuar entrando mesmo se uma blockchain parar. A primeira versão centralizada tem uma dependência explícita do diretório RicaGames para localizar e validar o perfil atual.

## Caminho de migração

| Momento | Fonte de autoridade | O que o jogador pode levar |
|---|---|---|
| Conta inicial | Diretório, chave pública ativa e vínculos do serviço | Frase pessoal ou cópia autorizada, exportação e recibos verificáveis. |
| Carteira externa opcional | Autorização do controlador da conta e prova separada da carteira | Associação assinada e revogável. O endereço não substitui o ID interno. |
| Conta programável em rede piloto | Contrato com política explícita de controle e recuperação | Endereço, rede, versão do contrato, responsáveis e procedimento para outro cliente localizá-lo. |
| Registro independente | Regras públicas de alteração com histórico, dados disponíveis e operadores alternativos | Continuidade pública verificável sem depender da API ou do domínio original. |

## Passagem de controle

1. O jogador escolhe quais dados e direitos tornar verificáveis. Exibir a correlação pública que o vínculo poderá criar. Não publicar os cadastros em massa.
2. Provar o controle de ambos os lados sobre o mesmo pedido temporário. Confirmar finalidade, identidade pseudônima, rede, endereço e versão. Rejeitar vínculo já ativo em outro perfil.
3. Validar a política futura em outro cliente, inclusive quem pode trocar responsáveis ou atualizar o contrato. A nova chave financeira nunca deriva da raiz conhecida pelo serviço de login.
4. Publicar apenas no estágio futuro autorizado. Manter o vínculo pendente enquanto a rede não confirmar. Repetições consultam o mesmo pedido. Falha não cria outra identidade nem revoga o acesso funcional.
5. Definir uma única autoridade por direito. Após a passagem, a rede decide o controle daquele direito. O diretório apenas acompanha uma projeção. Um reset administrativo não desfaz a transferência. Na divergência, bloquear a ação afetada e preservar o jogo comum.

## Padrões candidatos

- [ERC-4361](https://eips.ethereum.org/EIPS/eip-4361) para autenticação por endereço Ethereum e [ERC-1271](https://eips.ethereum.org/EIPS/eip-1271) para validação de assinaturas de contas contratuais. Se a rede estiver fora, usar outro método previamente cadastrado para acesso recreativo.
- [ERC-4337](https://eips.ethereum.org/EIPS/eip-4337) para avaliar contas programáveis e patrocínio de taxas. Recuperação, limites e delegações dependem das regras do contrato. Um único patrocinador obrigatório cria dependência.
- [EIP-712](https://eips.ethereum.org/EIPS/eip-712) para apresentar mensagens estruturadas. Exigir finalidade, domínio, sequência, expiração e consumo único. O padrão não evita repetições por si só.

**Aceite.** Desligar o provedor de rede e recuperar uma conta da primeira versão. Em estudo posterior, desligar o portal, localizar o registro em outro cliente e verificar o controlador atual. Uma frase de identidade isolada não recria uma carteira externa nem revela redes ou contratos que o jogador não registrou.
