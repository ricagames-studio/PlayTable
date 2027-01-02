# 08 · Dados, privacidade e portabilidade

[← 7](07-migracao.md) · [Índice](README.md) · [Avançar para 9 →](09-partidas.md)

**Regra de produto.** As palavras recuperam uma chave. Restaurar os dados depende de uma cópia acessível, íntegra e atual. Mostrar separadamente “última sincronização confirmada”, “cópia exportada” e “pendente neste aparelho”.

| Classe | Primeira entrega | Evolução possível |
|---|---|---|
| Perfil, preferências e fases | Cópia por conta, título e versão. Isolar fila offline e conflitos. | Arquivo cifrado legível por outro cliente. |
| Amigos e bloqueios | Relações privadas sob controle de acesso. | Exportação mínima que respeite os dados de terceiros. |
| Resultado competitivo | Histórico com regras, participantes pseudônimos e decisão. | Prova de integridade publicável por consentimento e finalidade. |
| Endereços de carteira | Sem exigência no cadastro. | Vínculo opcional sem publicar a relação com o histórico privado. |
| Dados civis e financeiros | Ausentes do login recreativo. | Ambiente do operador isolado, com finalidade, acesso e retenção específicos. |
| Sessões, segredos e biometria | Segredos fora dos saves. Biometria gerida pelo aparelho. | Nunca publicar ou incluir no arquivo de progresso. |

## Pacote de portabilidade

Incluir versão do formato, identificador público escolhido para exportação, chaves públicas pertinentes e sua cadeia de substituições, versão de derivação, índice dos jogos, revisão por jogo, dados exportáveis e comprovantes. Informar quem assinou cada afirmação e a data de referência. Uma cópia antiga não prova que a chave ainda está ativa.

O arquivo privado deve ser cifrado com chave de dados própria. Proteger essa chave para o mecanismo de recuperação do jogador e atualizar a proteção ao trocar de controlador. Verificar a leitura em dispositivo limpo antes de remover o acesso antigo. Poder importar o perfil offline não confere autoridade para recriar o saldo oficial.

## Independência progressiva

Na primeira entrega o diretório central ainda encontra os dados. Na fase descentralizada, replicar o índice assinado e as cópias cifradas em operadores independentes, permitindo exportação local. Testar descoberta a partir de outro cliente sem domínio, indexador ou armazenamento exclusivo do RicaGames. Um identificador de conteúdo não mantém o arquivo disponível sozinho. [Persistência no IPFS](https://docs.ipfs.tech/concepts/persistence/).

## Exclusão e comunicação

Distinguir apagar o perfil local, apagar Amigos em um jogo e encerrar a conta global. Mostrar efeitos, dispositivos atingidos, dados sujeitos a retenção e impossibilidade de apagar cópias públicas ou de terceiros. Não colocar em rede pública e-mail, documentos, dados de crianças, biometria, sessões, lista privada de relações ou a frase.

Antes de ativar coleta nova, revisar a [política atual](../../PRIVACY_POLICY.md), finalidade, base aplicável, minimização, atendimento ao titular e retenção por jurisdição. A [LGPD](https://www.planalto.gov.br/ccivil_03/_ato2015-2018/2018/lei/l13709.htm) é uma referência para a análise brasileira.

**Aceite.** Recuperar uma exportação válida em outro cliente, rejeitar cópia adulterada, informar a idade de uma cópia antiga e não criar crédito, vínculo social ou autoridade financeira pela importação.
