# Como repetir o laboratório

[Resultados](README.md) · [Medidas e estados](resultados.json) · [Resumos SHA-256 dos arquivos](manifesto.sha256)

## Localização e revisão

As quatro worktrees ficam lado a lado em `../RicaGames-viabilidade-web3` a partir da raiz PlayTable. A organização de origem é `ricagames-studio`. As bases foram fixadas a partir de master. A pasta de trabalho compartilhada seguiu recebendo alterações de outras sessões. Usar os identificadores abaixo para reproduzir a base do estudo.

| Worktree | Origem e branch do laboratório | Revisão de base | Fontes novas |
|---|---|---|---|
| identidade | jogos-core · lab/rg-identidade | `bbadbd61c17e3de0933fdef4a06a6943ad75b0c5` | `tests/rg_lab` com clientes Python e Node |
| cliente | PlayTable · lab/rg-cliente | `c2956aa8428be42ef4f1e11e6293f0778d3e5b8d` | `tests/rg_lab` com executor, perfis e referência Godot |
| servicos | RicaGames · lab/rg-servicos | `21f32a103cde9554b0b6934cc884f2bf298baa86` | `rust/tests/rg_lab` com diretório, verificador, continuidade e circuitos |
| financeiro | RicaGames · lab/rg-financeiro | `21f32a103cde9554b0b6934cc884f2bf298baa86` | `rust/tests/rg_lab` com livro, conversão, rotas e EVM |

As revisões de base não contêm os experimentos novos. Os 18 arquivos de laboratório permanecem locais nas worktrees. Uma cópia desses arquivos está em `evidencias/laboratorio.tar.gz` ao lado das quatro pastas. O manifesto inclui também cinco arquivos originais do cliente usados no projeto Godot temporário. O arquivo compactado só contém o material novo. As dependências temporárias e o aplicativo Godot ficam de fora.

## Ambiente usado

macOS 26.6.2 arm64, Python 3.13.0, Node 26.11.1 e Godot 4.7.2 estável em modo sem janela. O script `boards.sh` espera o executável em `Jogos/godot-4.7.2/Godot.app/Contents/MacOS/Godot`. Há dependência do isolamento `sandbox-exec` do macOS. A carga do Mac variou durante o teste. Durações são observações locais de três execuções, sem promessa de desempenho no produto.

A preparação de pacotes usa rede. Todos os executores de teste rodam com rede negada. Python também verifica a recusa de uma tentativa local antes de iniciar. Os geradores precisam gravar somente nos diretórios temporários de compilação e importação. Não usar configurações, segredos ou frases de contas reais.

### Com as dependências temporárias da sessão

A partir da raiz do PlayTable, com Python e Node nas versões acima no PATH, execute o seguinte bloco.

~~~sh
export RG_LAB="$(cd ../RicaGames-viabilidade-web3 && pwd -P)"
export RG_DEPS=/private/tmp/rg-viab-c2956aa
(cd "$RG_LAB" && shasum -a 256 -c ../PlayTable/docs/blockchain/manifesto.sha256)
sh "$RG_LAB/cliente/tests/rg_lab/check.sh"
~~~

### Se a pasta temporária tiver expirado

Preparar uma pasta nova com os pacotes abaixo. Manter a variável RG_LAB do bloco anterior e chamar novamente o executor. A pasta de evidências guarda os arquivos de trava npm do lote para conferir as versões transitivas.

~~~sh
export RG_DEPS="$(mktemp -d /private/tmp/rg-viab.XXXXXX)"
python3 -m pip install --target "$RG_DEPS/py" mnemonic==0.21 bip32utils==0.3.post4 ecdsa==0.19.2 six==1.17.0 cryptography==50.0.1
npm install --prefix "$RG_DEPS/js" --ignore-scripts --no-audit --no-fund @scure/bip32@1.7.0 @scure/bip39@1.6.0
npm install --prefix "$RG_DEPS/proof" --ignore-scripts --no-audit --no-fund circom2@0.2.22 snarkjs@0.7.6
npm install --prefix "$RG_DEPS/evm" --ignore-scripts --no-audit --no-fund @ethereumjs/evm@10.1.0 @ethereumjs/statemanager@10.1.0 @ethereumjs/util@10.1.0 solc@0.8.30 ethers@6.15.0
sh "$RG_LAB/cliente/tests/rg_lab/check.sh"
~~~

## Como ler o resultado

1. O executor roda A, depois B e C. O livro de UM e as posições USDC são independentes. Cada USDC simulado corresponde a um milhão de unidades mínimas. A conversão usa centésimos de UM.
2. A EVM interpreta o código compilado com alvo Shanghai. `SimpleStateManager` guarda o estado em mapas JavaScript. Cada trajetória começa vazia. Em `evm.runs[].results[].snapshots`, a sequência é instante, saldo 1, saldo 2, reserva e fase. Fases 0 a 3 representam adesão, jogo, disputa e encerramento. As recusas são as reversões esperadas verificadas pelo executor.
3. O Godot gera uma referência por jogo. Cada posição contém lance, tabuleiro e vencedor, com zero indicando partida aberta. O executor Python executa D e E. Ele confere as assinaturas Ed25519 e os estados de cada lance.
4. Os circuitos compilados são executados por snarkjs. Em `proofs`, cada prova original deve retornar verdadeiro e a entrada pública trocada deve retornar falso. Os parâmetros são gerados em memória para esse ensaio. As durações de geração e verificação excluem a preparação inicial.
5. Exigir código de saída zero e três amostras por caso. O arquivo JSON reúne os blocos do último lote completo. Em `tests`, o tempo corresponde ao caso inteiro em milissegundos. Em `measures`, os sufixos us e ms indicam microssegundos e milissegundos. Tempos, tamanhos de prova e chaves efêmeras variam entre lotes. Não somar ensaios auxiliares aos 24 casos.

## Perfil técnico de identidade usado no ensaio

BIP-39 em inglês, 128 bits, normalização NFKD, senha adicional vazia. Caminho BIP-32 experimental `m/727474'/1'/0'`, chave pública comprimida secp256k1 e ECDSA com SHA-256. O processo Node responde com os dois inteiros da assinatura em formato compacto. O verificador Python converte para DER. O fluxo do ensaio entre processos usa um canal local. O desafio tem finalidade de recuperação e expiração em tempo simulado. Este caminho não foi registrado como padrão de carteira.

O cofre de laboratório usa AES-GCM com chave em memória no mesmo processo. As confirmações adicionais, identidades sociais e escopos financeiros são simulados. Faltam cofre isolado, ciclo de vida das chaves, garantia de expurgo, autenticação de produção e revisão independente. O projeto não recebeu migrations, banco ou dados reais.
