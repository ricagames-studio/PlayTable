# O que funciona quando um serviço cai

[Resultados](README.md) · [Ensaio E1](casos/E1.md) · [Ensaio E2](casos/E2.md)

O teste remove uma dependência por vez de uma simulação em memória, aciona a função afetada e recoloca a dependência. O perfil confirmado está na fase 85. A rede financeira é uma dependência fictícia distinta do diretório de login. O sistema operacional bloqueou o acesso à rede externa durante os testes.

| Falha injetada | O que continua | O que para ou exige intervenção | Retomada observada |
|---|---|---|---|
| Diretório | Leitura de cópia assinada. Autoridade atual desconhecida. | Novo login social e recuperação por assinatura. | O desafio volta a localizar o perfil com a fase 85. |
| Cofre | Login social já vinculado e prova com cópia pessoal. | Exportação das palavras. | A nova autorização de exportação reproduz a cópia gerenciada. |
| Rede financeira | Acesso à conta e reserva de 6 preservados. | A simulação não avança para a queima. | Retomada pela mesma referência até 5,98 no destino. |
| Portal | Cancelamento da obrigação anterior pelo serviço disponível em B e devolução por prazo em C. | Nova reserva via portal. | Aberturas recompostas. B6 separa o efeito da queda adicional do árbitro. |
| Sala | Verificação independente com o histórico assinado completo. | Declarar vencedor a partir do histórico truncado. | O leitor reproduz a vitória sem consultar a sala. |
| Indexador | Reconstrução dos saldos pelo diário de quatro eventos confirmados. | Consulta pelo índice original. | A repetição da emissão não duplica crédito. |
| Réplica | A cópia local permite ler a fase 85. | Se o diretório também cair, a cópia sozinha não recupera a conta. | O diretório restaurado valida a autoridade. |

**Limite da restauração.** O registro exportado em E2 contém versão, identidade, época de controle, chave pública e fase. Um leitor separado confere a assinatura com uma chave de emissor previamente conhecida e abre a cópia cifrada com a chave de teste. Sem o diretório, o resultado é indeterminado quanto à atualidade. Depois da rotação, a cópia antiga continua válida como histórico. O perfil ativo permaneceu na fase 90. Um campo de saldo foi recusado.

**Implicação para o produto.** Entregar a frase resolve a posse da chave. A continuidade do progresso depende de cópias disponíveis. A independência financeira exige ainda um registro de obrigações e um caminho de saída. A perda simultânea de todas as réplicas, a mudança de operador real, a rede pública e a recuperação de infraestrutura não foram exercitadas.
