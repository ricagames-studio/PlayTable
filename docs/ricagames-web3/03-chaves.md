# 03 · Doze palavras e compatibilidade

[← 2](02-identidade.md) · [Índice](README.md) · [Avançar para 4 →](04-guarda.md)

**Objetivo.** Recuperar a mesma chave de identidade a partir das 12 palavras em outro aplicativo compatível, usando bibliotecas mantidas e padrões publicados. A primeira versão não consulta blockchain em nenhuma etapa.

## Perfil de recuperação proposto para a versão 1

| Escolha | Regra a validar |
|---|---|
| Origem | 128 bits gerados com aleatoriedade criptográfica do sistema. As palavras são sorteadas pelo processo BIP-39, nunca escolhidas livremente pela pessoa. |
| Frase | 12 palavras da lista inglesa BIP-39, na ordem original. Normalização e verificação de integridade conforme o padrão. Interface em português, inglês ou espanhol sem traduzir a frase. |
| Senha adicional do BIP-39 | Vazia na versão inicial para que a frase baste. PIN e biometria apenas desbloqueiam o dispositivo. |
| Derivação | BIP-32 em secp256k1 com ramo exclusivo e endurecido para identidade. Publicar o caminho exato, finalidade, representação da chave pública e formato de assinatura junto com os vetores de interoperabilidade antes de emitir qualquer conta real. |
| Descoberta | No cliente novo, reconstruir localmente as chaves de recuperação das versões suportadas e provar a posse para o diretório. A versão inicial precisa de um caminho fixo reproduzível sem o aparelho antigo. |
| Compatibilidade | Uma carteira que reconheça BIP-39 pode derivar outros endereços. Localizar o perfil RicaGames depende do caminho documentado e de um registro acessível. |

O [BIP-39](https://bips.dev/39/) descreve a frase e a geração da semente. O [BIP-32](https://bips.dev/32/) descreve a árvore de chaves. O [BIP-44](https://bips.dev/44/) organiza contas por finalidade e rede. Não anunciar um caminho próprio como padrão oficial de uma blockchain.

## Prova de recuperação

1. O cliente confiável verifica a frase no próprio aparelho. Nem a frase nem a semente entram em requisições, logs, salvamentos ou relatórios de falha.
2. O serviço fornece um desafio aleatório, de uso único e curta validade associado a serviço, ambiente, finalidade, versão e novo dispositivo.
3. O cliente assina a solicitação específica. O serviço valida a prova, o vínculo e a situação atual da chave e consome o desafio uma única vez.
4. O cliente recebe uma sessão de recuperação limitada. O segredo temporário é descartado. A chave de uso diário do aparelho é independente.

**Limite de interoperabilidade.** Não importar a frase patrimonial de outra carteira. Nunca usar uma frase que o RicaGames conhece para controlar ativos de valor, nem mesmo em outro ramo da árvore. Uma raiz comprometida expõe todos os seus ramos. Para ativos futuros, gerar uma raiz independente ou vincular uma carteira externa.

**Aceite.** Comparar vetores públicos e chaves públicas de dois clientes independentes sem chamadas de blockchain. Verificar frase fora de ordem, versão antiga, chave revogada, repetição do desafio e frase válida sem conta. A verificação das palavras sozinha nunca concede acesso.
