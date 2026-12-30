# Publicação iOS do PlayTable

O projeto da Apple está associado exclusivamente à equipe **Sierra Tecnologia
LTDA**, Team ID `28X7P94SF5`. O App ID é `org.playtable.app` e o registro
criado no App Store Connect é o app `PlayTable` (ID `6814064617`). Este
repositório continua em `github.com/ricagames-studio/PlayTable`; não há relação
com a organização Banlek.

## O que o workflow faz

`.github/workflows/release-appstore.yml` roda em um runner macOS, baixa a
versão do Godot registrada em `.godot-version`, instala o template iOS, roda a
suíte Python/GUT, exporta o projeto Xcode, importa temporariamente o
certificado e o provisioning profile, gera um IPA assinado e publica via
Fastlane.

- No [workflow iOS](../.github/workflows/release-appstore.yml), `workflow_dispatch` permite escolher `testflight` ou `appstore`. O destino `testflight` envia o pacote para testes.
- O destino `appstore` usa o ambiente protegido `appstore-production`. Um envio manual pode manter `submit_for_review` desligado.
- **Atenção às tags.** Publicar uma tag `ios-v<versão>` compatível com [export_presets.cfg](../export_presets.cfg) aciona o fluxo de App Store com pedido de revisão. O workflow define `IOS_AUTOMATIC_RELEASE=true`. Confirme essas opções antes de publicar a tag.
- A opção `submit_for_review` só deve ser ligada depois que metadados,
  classificação etária, privacidade, export compliance e status de comerciante
  estiverem preenchidos no App Store Connect.
- O texto completo do App Review Information fica em
  `fastlane/metadata/review_information/notes.txt` e é lido pelo Fastfile; não
  edite uma cópia diferente no pipeline.
- O [cliente de salas](../core/net/NetworkManager.gd) usa a API v2. Confira [salas](server/salas.md), [Amigos](server/amigos.md) e [cassino simulado](server/cassino-instalacoes.md) ao descrever a rede para revisão.

## Secrets do GitHub

Configure os secrets no repositório `ricagames-studio/PlayTable` — nunca versiona
arquivos `.p12`, `.mobileprovision`, `.p8` ou senhas:

| Secret | Conteúdo |
| --- | --- |
| `IOS_CERTIFICATE_BASE64` | certificado Apple Distribution em `.p12`, codificado em Base64 |
| `IOS_CERTIFICATE_PASSWORD` | senha do `.p12` |
| `IOS_PROVISIONING_PROFILE_BASE64` | provisioning profile App Store para `org.playtable.app`, em Base64 |
| `APPSTORE_CONNECT_API_KEY_ID` | Key ID da chave da API do App Store Connect |
| `APPSTORE_CONNECT_ISSUER_ID` | Issuer ID da equipe Sierra Tecnologia LTDA |
| `APPSTORE_CONNECT_API_PRIVATE_KEY_BASE64` | arquivo `.p8` da mesma chave, em Base64 |

Exemplos locais para produzir Base64, sem copiar o arquivo para o Git:

```bash
base64 -i AuthKey_XXXXXXXXXX.p8 | tr -d '\n'
base64 -i PlayTable_Distribution.p12 | tr -d '\n'
base64 -i PlayTable_AppStore.mobileprovision | tr -d '\n'
```

O provisioning profile precisa ser de distribuição para a App Store, ter
`application-identifier` igual a `28X7P94SF5.org.playtable.app` e
`get-task-allow=false`. O workflow valida esses pontos antes de assinar.

## Conferência antes do envio

Confira na versão escolhida a descrição, palavras-chave, suporte, privacidade, capturas de iPhone e iPad, classificação etária, export compliance e status de comerciante da UE. Compare o [texto de privacidade](../PRIVACY_POLICY.md) com a [página HTML](privacy.html) e a URL HTTPS informada à loja.

Antes de usar `submit_for_review=true`, conclua
[`docs/app-store-connect/physical-device-qa.md`](app-store-connect/physical-device-qa.md)
em iPhone e iPad físicos com o mesmo pacote e configure a variável protegida
`IOS_REVIEW_RECORDING_REFERENCE` com a referência do vídeo anexado no App Store
Connect. O lane falha deliberadamente se essa evidência estiver ausente.
