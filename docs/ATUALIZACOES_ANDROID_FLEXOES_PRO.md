# Atualizações dentro do Flexões Pro

**Estado:** consulta, transferência e passagem ao instalador estão ligadas
em código. Nenhuma compilação atual tem o instalador ativo. Não existe
Release publicada nem ensaio A → B num Android. A app não consulta,
descarrega ou instala nada ao arrancar.

## Primeira transição, sem desinstalar a beta

Inspeção dos APKs de teste já existentes:

| APK entregue | ID Android | Código |
| --- | --- | --- |
| Beta 1.10 ARM64 | `com.example.flexoes_pro.teste.v14.fix` | 2014 |
| Beta 1.11 ARM64 | `com.example.flexoes_pro.teste.v15.fix` | 2015 |

A beta 1.11 tem um certificado Android Debug. Os IDs já são diferentes
entre as duas versões. Nenhuma é uma base compatível para o futuro canal
com ID estável e certificado de distribuição. Não se conhece o que está
instalado no aparelho do utilizador só por inspecionar estes ficheiros.

A transição é lado a lado. Manter a beta antiga instalada, concluir um
treino em curso se se pretender incluí-lo no histórico, exportar os
treinos, importar na nova instalação e conferir contagens e séries.
Exportar e restaurar definições/rotinas em ficheiro separado quando as
duas versões o suportarem. Os ficheiros portáteis **não transferem
rascunhos, XP ou marcações do Natal**. Não prometer a migração desses dados
entre pacotes nem apagar a instalação antiga antes de conferir.

## Canal e verificação

A opção «Verificar atualização» só fica disponível numa compilação
Android de distribuição opt-in, com os valores
`FLEXOES_ENABLE_RELEASE_CHECK=true`, `FLEXOES_RELEASE_PACKAGE` e
`FLEXOES_RELEASE_SIGNER_SHA256` explicitamente aprovados. Apenas a
impressão digital pública do certificado entra na compilação. Nunca
incluir chaves, palavras-passe, PATs ou tokens GitHub.

O botão «Descarregar atualização» requer ainda
`FLEXOES_ENABLE_RELEASE_INSTALL=true` e a opção Gradle
`-PflexReleaseInstaller=true` no APK fora da Play Store. As duas opções
são independentes e vêm desativadas. O manifesto especial é aplicado
apenas ao build type `release` com essa opção. Não usar esta variante
na Play Store. A compilação opt-in exige um ID estável aprovado e um certificado
de distribuição que coincida com o ID e o SHA-256 configurados no
Flutter. O ID base das compilações normais permanece inalterado.
Apenas a variante release existe nesse modo; é incompatível com o
laboratório debug de recuperação. Não usar esta variante na Play Store.

**Configuração do operador de lançamento:** no ambiente seguro de
compilação, associar `ORG_GRADLE_PROJECT_flexReleaseInstaller=true` a
`FLEXOES_RELEASE_PACKAGE`, `FLEXOES_RELEASE_SIGNER_SHA256`,
`FLEXOES_RELEASE_KEYSTORE` (caminho absoluto fora do repositório),
`FLEXOES_RELEASE_KEY_ALIAS`, `FLEXOES_RELEASE_STORE_PASSWORD` e
`FLEXOES_RELEASE_KEY_PASSWORD`. Passar ao Flutter apenas os quatro
`dart-define` públicos: os dois indicadores com valor `true`, o ID
e a impressão digital. Nunca passar passwords em argumentos ou
`dart-define`, nem guardar ou imprimir os segredos. O Gradle recusa
configuração incompleta, ID de exemplo, certificado Android Debug,
impressão divergente e opções Flutter duplicadas ou divergentes.
Um ficheiro de teste com um ID de laboratório deve usar uma chave
efémera e ficar fora da distribuição.

Antes de publicar, conferir o manifesto final de ambas as compilações:
a normal não deve ter permissão de instalação nem o fornecedor do APK;
a sideload deve ter apenas o fornecedor privado na cache dedicada.

Após toque, o Android lê a identidade da **própria instalação**. Se o ID,
certificado único ou configuração não coincidirem, não há pedido de
rede. A consulta propõe só um código de versão estritamente maior para
o mesmo pacote. Não lê ou transmite treinos, histórico ou credenciais.

Usar GitHub **Releases**, não links de artefactos de Actions. Tags
`android-v<CODIGO>` e nomes fixos `Flexoes-Pro-Android.apk` e
`flexoes-update.json`. A consulta usa a última Release pública elegível
no Pushups-pro. Publicar um APK num repositório público torna o ficheiro
descarregável por terceiros: não publicar sem aprovação. Se o canal
tiver de ser só por convite, escolher distribuição privada separada
ou autenticação adequada; o leitor atual não é um canal privado.

## Regra de entrega antes de publicar

Usar `scripts/verify_android_update_pair.py --help` para a verificação
com `aapt` e `apksigner`. Com os APKs já fechados e imutáveis, conferir
a versão anterior e a candidata contra o ID e o certificado aprovados
e gerar metadados só se ambas passarem. O teste não instala nem publica.
A transferência grava numa cache privada e só devolve o APK quando
tamanho e SHA-256 coincidem. Para abrir o instalador, o Android volta a
verificar o tamanho, SHA-256, pacote, código, nome, SDK mínimo e o
certificado único do APK, igual ao da instalação e à impressão digital
configurada. Uma falha fecha o caminho de instalação. O manifesto
não substitui a assinatura do APK. A cache precisa de espaço para duas
cópias e uma reserva; sobras antigas são limpas apenas na cache dedicada.

«Descarregar» e «Instalar» são toques separados. Em Android 8 e superior,
se a origem não estiver autorizada, a app mostra um botão para abrir
as definições do sistema. Ao regressar, é preciso tocar novamente em
«Instalar». Não aceitar automaticamente a permissão, nem a instalação.
O instalador do sistema recebe só acesso temporário de leitura ao APK.
«Instalador aberto» não significa «atualização instalada».

Executar duas versões consecutivas na **mesma** instalação isolada,
com histórico, rotinas e rascunho fictícios. Confirmar cancelamento,
recusa de pacote/certificado diferentes, instalação confirmada pelo
Android, preservação após o primeiro arranque e o comportamento se não
houver rede ou espaço. Ensaiar também permissão recusada e revogada,
arquivo válido em Android 13, cancelamento e segundo toque, retomada após
perda de foco e presença/ausência do manifesto nas variantes. Não publicar, alterar chaves ou trocar a base
ativa como efeito da consulta. O APK da próxima versão é gerado apenas
para uma entrega validada, não para cada commit.

## Triagem da compilação antes de gerar APK

O workflow `flex-android-preflight.yml` na branch de trabalho
resolve o projeto Gradle e verifica o manifesto Android para as
variantes normal, de distribuição e de laboratório com uma chave
efémera. Executa só `:app:processReleaseMainManifest`; não empacota
nem publica um APK. Uma execução aprovada verifica a configuração
do build. A instalação, o armazenamento dos treinos e as ABIs
continuam a exigir o ensaio separado abaixo.

## Roteiro para testar sem perder treinos

**Beta instalada:** ainda não testa a atualização interna. Se quiseres
testar a retoma, faz um treino curto, volta a **Hoje** sem terminar, fecha
e reabre a app. A contagem da série e o rascunho devem continuar
disponíveis se essa beta tiver retoma. Nenhum destes passos exige
desinstalar ou limpar dados. Faz a cópia dos treinos concluídos antes
de passar à instalação estável lado a lado.

**Canal local de laboratório (sem GitHub nem dados reais):** quando
for altura do ensaio, os dois builds opt-in usam o mesmo ID isolado
com sufixo `.upgradelab` e a mesma chave efémera de teste, com códigos
A < B. Ativar `ORG_GRADLE_PROJECT_flexUpdateLab=true` além das opções
de assinatura e sideload; a compilação recusa o sufixo em distribuição
normal. Não há acesso à Internet nesse percurso do atualizador.

No emulador de ensaio, abrir a app A e tocar em «Verificar atualização»
para inicializar a diretório específico da app (criar o subdiretório `update-fixture` com ADB). Usar o verificador de par
para criar `flexoes-update.json` para B. Copiar para
`/sdcard/Android/data/<id-isolado.upgradelab>/files/update-fixture/`
apenas o manifesto e B com o nome `Flexoes-Pro-Android.apk`, usando
`adb -s <emulador>` no perfil inicial. Se não houver acesso a essa
pasta no emulador, parar o ensaio; não alterar permissões gerais
nem usar o telefone pessoal. O manifesto não contém caminhos:
o laboratório usa nomes fixos. O APK transita pela mesma cache,
verificação de assinatura e confirmação Android da distribuição.
Isto não testa a entrega por GitHub nem a compatibilidade em ARM64.

**Ensaio de distribuição (dois APKs aprovados):**

1. Num emulador descartável, instalar A com sufixo `.upgradelab`, sem
   importar informação real. Criar um treino concluído e outro por
   concluir; anotar séries, repetições e XP quando disponível. Na
   preparação local da fixture técnica, usar o [guia de recuperação](ENSAIO_RECUPERACAO_SQLITE_ANDROID.md)
   como referência para os resultados esperados, não reutilizar o pacote
   `.recoverylab` nem injetar pelo runner debug num APK de distribuição.
2. Com B disponível para A num canal de ensaio, ir a **Ajustes → Atualizações**,
   verificar a versão, descarregar B e tocar em **Instalar**. Se o Android
   pedir permissão, autorizar apenas o Flexões Pro da instalação de teste
   e voltar à app. Cancelar na primeira caixa do instalador. Reabrir e
   confirmar que A, os treinos e o rascunho continuam presentes.
3. Repetir, confirmar no instalador e reabrir. Confirmar que B está
   instalado sem remover A, o histórico não mudou e o rascunho abre
   com a mesma contagem. Terminá-lo, fechar e reabrir. O histórico deve
   ganhar exatamente uma entrada; não deve sobrar um rascunho duplicado.
4. Para confirmar **qual APK está instalado**, executar em cada fase:

   ```sh
   python3 scripts/verify_android_update_rehearsal.py \
     --serial emulator-5554 --phase baseline \
     --package <id-isolado.upgradelab> --signer-sha256 <sha256-publico> \
     --current A.apk --candidate B.apk
   ```

   Substituir os valores entre `< >` pelos valores reais, sem os sinais,
   e usar `cancelled` após cancelar e `confirmed` após confirmar.
   O script só aceita emulador e pacote isolado; lê a versão, assinatura
   e SHA-256 do APK base. Não instala, não lê treinos e não certifica os
   resultados da interface. Um teste que instale B diretamente, sem
   abrir o instalador pela app, serve para testar retenção de dados,
   não confirma o botão nem o canal de atualização.


Referências: [regras Android de compatibilidade](https://developer.android.com/google/play/app-updates),
[certificados Android](https://developer.android.com/studio/publish/app-signing),
[ficheiros GitHub Releases](https://docs.github.com/en/rest/releases/assets).

Referências adicionais: [FileProvider Android](https://developer.android.com/reference/androidx/core/content/FileProvider),
[coleta de certificados no Android 13](https://android.googlesource.com/platform/frameworks/base/+/refs/tags/android-13.0.0_r1/core/java/android/content/pm/PackageManager.java#8072).
