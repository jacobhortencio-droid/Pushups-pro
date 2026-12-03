# Flexões Pro (Flutter Multiplataforma)

Aplicativo de contagem de flexões por toque no ecrã (queixo, nariz, testa ou toque manual) com proteção anti-duplo-toque, temporizador de pausas configurável, retorno por voz/som/vibração, rotinas personalizadas, estatísticas e o **Desafio de Natal (03/12 a 25/12)** integrado.

## Evolução atual

A versão melhorada inclui um tema Material 3 centralizado, base visual Liquid Glass reutilizável, cronómetros calculados por tempo real para manter a precisão após pausa/minimização e persistência local resiliente. Consulte `CHANGELOG.md` para o registo completo e `lib/core/` para os tokens e componentes partilhados.

## Como compilar e instalar em múltiplos dispositivos

1. Certifique-se de ter o **Flutter SDK** instalado (`flutter doctor`).
2. Extraia esta pasta e abra o terminal dentro dela:
   ```bash
   cd flexoes_pro_flutter
   ```
3. Gere os arquivos nativos das plataformas desejadas (Android, iOS, Web, Windows, macOS, Linux):
   ```bash
   flutter create .
   flutter pub get
   ```
4. **Validar qualidade e testes:**
   ```bash
   dart format lib test
   flutter analyze
   flutter test
   ```

5. **Instalar no Android (APK):**
   ```bash
   flutter build apk --release
   ```
   O arquivo estará em `build/app/outputs/flutter-apk/app-release.apk`.
   *(Dica Android: em `android/app/src/main/AndroidManifest.xml`, adicione `<uses-permission android:name="android.permission.VIBRATE"/>` se necessário.)*

6. **Instalar no iPhone / iPad (iOS via macOS + Xcode):**
   ```bash
   flutter build ios --release
   ```
   Ou execute direto no dispositivo conectado: `flutter run --release`.

7. **Executar na Web ou Desktop:**
   ```bash
   flutter run -d chrome
   flutter run -d windows   # ou macos / linux
   ```
