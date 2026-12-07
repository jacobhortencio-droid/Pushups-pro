# Atualizações dentro do Flexões Pro

**Estado:** consulta preparada e desativada nas compilações atuais. A
transferência com verificação de tamanho e SHA-256 existe em código, mas
ainda não está ligada a um botão nem ao instalador Android. A app não consulta
nem instala nada ao arrancar.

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
A transferência preparada grava num diretório privado e só devolve o
ficheiro quando tamanho e SHA-256 coincidem. Um erro não devolve um APK
parcial. **Antes de chamar o instalador Android**, falta conferir novamente
ID, código de versão e certificado do APK descarregado. O manifesto
não substitui a assinatura do APK.

Executar duas versões consecutivas na **mesma** instalação isolada,
com histórico, rotinas e rascunho fictícios. Confirmar cancelamento,
recusa de pacote/certificado diferentes, instalação confirmada pelo
Android, preservação após o primeiro arranque e o comportamento se não
houver rede ou espaço. Não publicar, alterar chaves ou trocar a base
ativa como efeito da consulta. O APK da próxima versão é gerado apenas
para uma entrega validada, não para cada commit.

Referências: [regras Android de compatibilidade](https://developer.android.com/google/play/app-updates),
[certificados Android](https://developer.android.com/studio/publish/app-signing),
[ficheiros GitHub Releases](https://docs.github.com/en/rest/releases/assets).
