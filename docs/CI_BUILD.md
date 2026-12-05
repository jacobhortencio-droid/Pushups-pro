# Build automático Android

O workflow `.github/workflows/android-apk.yml` é executado automaticamente em cada push para `main` e também pode ser iniciado manualmente em **Actions → Android APK ARM64 → Run workflow**.

Cada execução instala Flutter 3.50.1, executa `flutter pub get`, roda `flutter test` e compila um APK release ARM64 com `--split-per-abi`. O APK e o ficheiro `SHA256SUMS.txt` ficam disponíveis na área **Artifacts** da execução durante 30 dias.

A compilação usa a configuração de assinatura debug atualmente presente no projeto. Isso permite distribuir um APK de validação sem guardar uma keystore privada no GitHub. Para publicação na Play Store, a próxima fase deve adicionar uma keystore de produção através de GitHub Secrets, sem colocar credenciais no repositório.

O workflow não publica automaticamente na Play Store. Ele gera e entrega o artefacto no GitHub Actions; a publicação numa loja continua a ser uma ação separada e controlada.
