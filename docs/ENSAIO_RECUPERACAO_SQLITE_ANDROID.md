# Ensaio Android da recuperação SQLite em sombra

Estado: preparado; ensaio instalado ainda por executar. Não é uma migração
ativa, nem teste de atualização de uma instalação de produção. O histórico
continua em SharedPreferences.

## Preparação da instalação isolada

- Usar emulador descartável ou aparelho dedicado a testes, com o serial
  identificado. Não usar a instalação diária, não importar dados reais e
  não limpar o pacote normal. Usar Flutter, JDK e SDK fixados no repositório.
- Numa cópia limpa, resolver dependências com
  `flutter pub get --enforce-lockfile`. Confirmar que
  `android/local.properties` aponta para os SDK Android e Flutter locais.
  Usar a versão Gradle de `android/gradle/wrapper/gradle-wrapper.properties`.
  Com o ambiente de Android pronto, o ensaio usa apenas os alvos de debug:
  `gradle -p android -PflexRecoveryLab=true :app:assembleDebug :app:assembleDebugAndroidTest`.
- Inspecionar os dois manifestos empacotados antes de instalar. O APK da
  app deve ser depurável e ter o ID exato
  `com.example.flexoes_pro.recoverylab`; o APK de teste deve apontar para
  esse pacote e para o runner
  `com.example.flexoes_pro.RecoveryLabInstrumentation`. Inspecionar os
  ID/runner com as ferramentas Android do SDK, não apenas pelo nome do
  ficheiro. Se algum não corresponder, parar sem instalar.
- Instalar apenas esses dois APKs de debug no serial de teste confirmado e
  correr o runner registado. Com o ID de testes predefinido, o comando é:
  `adb -s <serial-de-teste> shell am instrument -w com.example.flexoes_pro.recoverylab.test/com.example.flexoes_pro.RecoveryLabInstrumentation`.
  Exigir a mensagem `PASS` e código de resultado `-1`; uma falha não
  conta como sucesso mesmo se o comando adb tiver saído com código 0.

## O que o runner verifica

1. Recusa um pacote diferente ou não depurável antes de ler ou escrever
   preferências. Só insere a fixture de treino em preferências vazias;
   aceita repetir com a mesma fixture, mas nunca substitui outra.
2. Prepara cinco chaves sintéticas, com histórico, marcações de Natal,
   XP e um rascunho por concluir. Verifica uma cópia anterior num
   subdiretório novo em `noBackupFilesDir`.
3. Provoca falhas independentes ao abrir o registo e reservar a nova cópia
   (obstáculos de diretório removidos pelo teste). Confirma que a cópia
   anterior coincide byte a byte e as cinco chaves permanecem intactas.
   A ponte hoje trata esses erros de ficheiro como `shadow_io`. Isto não
   tenta reproduzir ENOSPC do sistema de ficheiros.
4. Aplica uma quota SQLite de oito páginas só a uma cópia nova.
   Exige `shadow_no_space`, confirma a cópia anterior e as cinco chaves,
   retira a quota e exige escrita mais releitura completas sem duplicação.
   Não reserva nem enche o espaço do dispositivo.

O runner chama a ponte Java diretamente; não testa o transporte Flutter.
Os testes Flutter simulam o canal separadamente. O harness SQLite/JDBC
do computador executa a mesma verificação de falhas de reserva, mas nem
esse teste, nem a compilação Java, substituem a execução instalada.

## Arranque a frio, rascunho e critério para continuar

- Depois do runner, abrir **o pacote isolado**. Antes de confirmar
  qualquer alteração, verificar os três treinos da fixture e XP 30.
  Hoje deve mostrar **Verificar treino** sem guardar o rascunho por si.
- Fechar completamente o processo do pacote isolado, voltar a abrir e
  confirmar que continua pendente. Só então escolher **Concluir gravação**.
  Reabrir a app outra vez e confirmar um único treino adicional com
  cinco flexões nas séries 2 + 3 e XP total 40 (mais 10). As marcações
  de Natal e os treinos anteriores não devem mudar.
- Não usar importação JSON como substituto: o ficheiro portátil não
  contém o rascunho, XP ou marcações de Natal. Não modificar nem promover a
  cópia de sombra. Uma futura troca real exige um teste separado de
  retorno à versão anterior, mantendo a origem e a identidade instaladas.

Registar apenas SHA do código, ID, API, arquitetura, tipo de aparelho,
resultados e falhas. Não anexar bases ou preferências a tickets ou CI.
