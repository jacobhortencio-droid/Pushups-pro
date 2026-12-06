# Qualidade e APK Android

Na branch `jacob/flexoes-pro-plano-integral`, o fluxo de qualidade executa
análise e testes sem produzir APK/AAB. O fluxo de APK recusa outras refs além
de `refs/heads/main` e `refs/heads/jacob/flexoes-pro-estabilizacao` logo no
primeiro passo. O filtro de `push` não restringe a execução manual:
[documentação do GitHub](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#workflow_dispatch).
Não acionar o fluxo de APK para testar este bloqueio.

Nas duas branches admitidas, o fluxo de APK mantém Flutter 3.50.1, Flutter
test e ARM64 com `--split-per-abi`. Em estabilização, também prepara x86_64
para o ensaio em emulador e usa a identidade isolada do beta anterior. A
assinatura configurada atualmente é de teste, não de produção. O artefacto
e o ficheiro SHA-256 ficam em **Artifacts** durante 30 dias; nenhuma
publicação em loja é automática.

## Antes do próximo beta

1. Aprovar a estratégia de identificação e continuidade. Não reutilizar
   silenciosamente a identidade derivada de `1.11.0+15` nem publicar o ID
   base como se fosse isolado. Usar uma identidade nova se a entrega for
   lado a lado; se for uma atualização no lugar, preservar identidade,
   certificado compatível e avançar o código de versão.
   [Regras Android](https://developer.android.com/google/play/app-updates).
2. Confirmar no APK final, antes de disponibilizar: aplicação ID, nome
   no launcher, versionName, versionCode, ABI, certificado e permissões.
3. Confirmar arranque seguro com R8, inicialização da câmara e do
   detetor, e fluxo de uso num ARM64 real. Testar lado a lado com a versão
   anterior e a transferência JSON (incluindo uma exportação real do beta).
4. Incluir a soma SHA-256 e dizer quais limites continuam por verificar.
   Merge, assinatura de produção e publicação ficam fora deste passo.

O guard foi testado em Bash local; não se disparou nenhum fluxo de APK.
