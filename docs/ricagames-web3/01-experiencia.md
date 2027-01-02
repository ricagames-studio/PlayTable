# 01 · Como o jogador entra e troca de aparelho

[Índice](README.md) · [Avançar para 2 →](02-identidade.md)

**Decisão proposta.** Oferecer a conta no Perfil e ao solicitar uma função que dependa de identidade. Preservar a entrada direta nos jogos locais. Usar a mesma experiência nos demais títulos por meio da biblioteca compartilhada.

## Primeira visita

~~~text
Conta RicaGames                       Criar conta  |  Entrar

Leve seu progresso para outro aparelho

[ O RicaGames guarda minha chave  › ]
  Google, Apple, passkey ou e-mail
  Você pode fazer uma cópia das 12 palavras depois.

[ Eu guardo as 12 palavras        › ]
  Sem e-mail obrigatório. Guarde sua cópia em local seguro.

             Continuar sem conta
~~~

Na conta gerenciada, explicar quem pode reconstruir a chave antes do consentimento. Na pessoal, exibir as palavras apenas no dispositivo confiável, confirmar posições aleatórias e registrar a chave pública depois da confirmação. Se interromper, preservar o perfil visitante e retomar a criação sem produzir duas contas.

## Uma jornada completa

1. Ana faz 85 fases no Android. Abre **Perfil → Proteger meu progresso**. O aplicativo mostra qual perfil local será vinculado.
2. Ela escolhe Google e guarda gerenciada. A tela distingue “Conta criada”, “Sincronização em andamento” e “Fase 85 salva”. O último estado exige confirmação do servidor.
3. Em **Segurança → Fazer minha cópia**, confirma novamente a identidade e anota as palavras. A interface informa que o RicaGames ainda mantém uma cópia.
4. Depois de perder o Android e o Google, Ana escolhe **Entrar → Recuperar com 12 palavras** no aplicativo oficial em seu iPhone. O dispositivo assina a prova localmente e recebe o último progresso confirmado.
5. Ela encerra a sessão antiga, revisa os métodos vinculados e cadastra uma passkey. A tela informa se houve partidas locais ainda sem sincronização.
6. No portal, Ana escolhe “Aprovar com meu celular”. Na TV, a permissão oferecida é “Apenas assistir”. Nenhuma dessas telas pede a frase.

## O que a pessoa vê ao voltar

~~~text
Torre 28                                      Conta RicaGames
Giro de Palavras                             Fase 85 confirmada
Guarda da chave                              RicaGames e você
Acessos                                      Google · Passkey
Aparelhos                                    Revisar sessões
Meus dados                                   Exportar · Apagar
Segurança                                    Mudar a guarda
~~~

Mostrar somente informações confirmadas para aquela conta. O exemplo acima ilustra uma conta com os dois métodos ainda vinculados. Uma área de dinheiro só existiria em produto, território e canal autorizados. Nesta primeira entrega, não há endereço para receber fundos, cotação ou botão de aposta.

**Aceite.** Cancelar em qualquer tela devolve a pessoa ao perfil anterior. Trocar de conta no mesmo tablet isola as partidas, os nomes e os dados pendentes. Uma frase válida sem conta correspondente oferece nova tentativa ou outro acesso, sem criar um perfil vazio automaticamente.
