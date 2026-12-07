# Procedência das dependências Android vendorizadas

O ficheiro `third_party/provenance.json` inventaria os cinco pacotes
Pub que o projeto substitui por pastas locais. Para cada pacote regista
versão, URL do arquivo de origem, SHA-256 publicado pela API do Pub,
licença upstream, SHA-256 do conjunto de ficheiros no Git e a lista exata
das diferenças em relação ao arquivo. Todas as licenças coincidiram com
os originais; não foram encontrados ficheiros upstream omitidos.

| Pacote | Licença | Alterações locais encontradas |
| --- | --- | --- |
| camera_android 0.10.13 | BSD-3-Clause | SDK de compilação, preparação NV21 no fluxo de análise e teste nativo. |
| flutter_inappwebview_android 1.1.3 | Apache-2.0 | Ficheiro padrão de regras de otimização no Gradle. |
| flutter_plugin_android_lifecycle 2.0.35 | BSD-3-Clause | SDK de compilação no Gradle. |
| google_mlkit_commons 0.13.0 | MIT | SDK de compilação, canal de erro serializável e conversão de imagem. |
| google_mlkit_pose_detection 0.16.1 | MIT | SDK de compilação no Gradle. |

## Verificação

O CI de qualidade, sem APK, verifica antes de resolver dependências:

```sh
python3 scripts/verify_vendored_dependencies.py
```

Este passo não faz pedidos de rede. Verifica a correspondência entre
pastas rastreadas, `pubspec.lock`, versão local, licença presente, número de
ficheiros e o resumo criptográfico de caminhos/conteúdos. O ficheiro de
inventário não é um mecanismo de autorização: tem de ser revisto no diff
da mesma alteração.

Para repetir a comparação upstream: confirmar o SHA-256 na API oficial
do Pub, descarregar os arquivos de `archive_url` para uma pasta de
trabalho como `<nome-do-pacote>.tar.gz` e executar:

```sh
python3 scripts/verify_vendored_dependencies.py --archives <pasta-dos-arquivos>
```

O verificador lê os arquivos sem os extrair. Compara todos os ficheiros
e a licença, e falha se o SHA-256 ou a lista de diferenças não
corresponder. Num upgrade, rever primeiro as diferenças de código
Android, as condições da licença e o impacto nos testes. Não atualizar
os hashes mecanicamente para fazer passar o CI.

Isto não é um SBOM completo nem um rastreio de vulnerabilidades:
não valida dependências Gradle transitivas empacotadas, tráfego,
compatibilidade binária ou licenças de todos os recursos do APK.
