# Flexões Pro — registo de evolução

## Em desenvolvimento

- Treino híbrido: introduzido o motor Dart de circuitos de força, corda, isometria e descanso. Ainda sem interface ou gravação híbrida e sem alterações aos treinos existentes.

- Assinatura da distribuição Android opt-in exige ID estável, chave fora do projeto e impressão digital correspondente; não recorre à assinatura debug. O teste Flutter reabre a fixture com preferências persistidas e verifica que o rascunho só é concluído uma vez.

- Canal Android opt-in: descarregar e instalar por ações separadas. O Android verifica a assinatura e confirma a instalação; a compilação padrão permanece sem a permissão. Ainda sem publicação nem teste físico de atualização.

- Ao regressar à app, o descanso mostra logo o tempo certo. Se acabou em segundo plano, a série seguinte fica disponível sem um aviso atrasado.

- Se a app perder o foco enquanto a câmara está a voltar automaticamente, a próxima série espera por confirmação manual, sem perder a série anterior.

- O contador manual apresenta uma ação única ao leitor de ecrã. No primeiro teste de enquadramento só se começa a contar depois de a câmara fornecer imagem.

- Hoje mostra a ação certa para continuar um treino aberto, retomar um rascunho ou verificar uma gravação pendente.

- Atalho para o primeiro treino em Hoje: contagem por toque ou teste de enquadramento antes de contar. A retoma de um rascunho tem prioridade.

- Cartão de evolução em PNG com prévia e indicadores escolhidos pelo utilizador, sem partilha automática. Silencioso cancela também uma amostra de voz pendente.

- Voz portuguesa opcional para repetições e avisos, usando uma voz local já instalada ou o som do sistema como reserva. Ajustados os seletores das Definições para texto grande.

- O diagnóstico da câmara tem prévia e cópia voluntária de informação técnica, mesmo quando o arranque da câmara falha.

- A Evolução reutiliza a ordenação do histórico ao mudar os filtros e calcula recordes apenas para as datas necessárias.

- Na câmara, pode-se ativar a estimativa do tempo da última flexão acompanhada, com indicação do número de fotogramas. Quando faltam dados o contador continua independente.

- Nova temporada pessoal mensal: o objetivo renova no calendário e conta dias com flexões guardadas, sem mexer no XP ou no Desafio de Natal.

- Guia 3D de flexões nos joelhos, com os apoios visíveis e o mesmo atleta estilizado. As quatro variantes do guia têm agora demonstrações 3D.

- A flexão na parede ganha guia 3D com o atleta estilizado. O visualizador deixa de abrir um servidor HTTP local e conserva a alternativa em 2D.

- Atleta estilizado com rosto, cabelo e roupa de treino no guia de apoio elevado, com um modelo mais leve.

- Novo modelo 3D do apoio elevado, com mãos assentes numa superfície firme e reprodução independente da contagem.

- Guia 3D abre de lado, alterna para diagonal e pode voltar à posição inicial sem reiniciar a reprodução.

- Evolução mostra recordes por apoio e compara as duas últimas semanas completas de cada variante.

- Tempo sob tensão passa a contar cinco sessões completas da rotina dedicada, com guia de descida de 3 s e sem medir a cadência real.

## 1.11.0 beta

- Exportação JSON de treinos concluídos e importação de JSON ou dos CSV anteriores, pelo seletor do Android, com prévia e conflitos preservados.
- Remoção da permissão de microfone herdada e inspeção de permissões no APK final.
- Nova instalação de teste separada. As preferências, XP e rascunhos ainda não migram.


## 1.9.0 — Fase 6: Contagem inteligente por câmera

- Adicionado workflow GitHub Actions que executa testes e gera automaticamente o APK release ARM64 a cada push na branch `main`, além de permitir execução manual.
- O APK e o respetivo SHA-256 são publicados como artefactos da execução por 30 dias; o processo usa a assinatura debug do projeto apenas para validação, não para publicação Play Store.
- Adicionada máquina de estados offline para reconhecer somente a sequência posição superior → descida → posição inferior → subida, sem exigir contacto do queixo com o chão.
- A decisão usa ângulo do cotovelo, alinhamento ombro–anca–tornozelo, suavização, histerese, confiança mínima e cooldown contra contagem dupla.
- Integrado stream de câmera Android com `camera`, `camera_android` e `google_mlkit_pose_detection`, com preview lateral, guia visual, confiança e fase atual.
- Adicionada gestão de ciclo de vida, descarte de frames atrasados, encerramento do detector e tratamento de câmera/permissão indisponível.
- Mantido o botão manual como fallback explícito; o modo preferido fica persistido em `AppSettings`.
- Adicionadas permissões de câmera e compatibilidade Android API 24+ / compile-target 35.
- Incluídos testes unitários da máquina para sequência válida, movimento incompleto, ruído, baixa confiança e reset.
- Versão atualizada para `1.9.0+10`; APK ARM64 será gerado como Fase 6.
- Validação: `flutter test` passou com 13 testes. O APK ARM64 ficou bloqueado pelo AAPT2 do ambiente: os `android.jar` locais das plataformas 35 e 36 falham com `RES_TABLE_TYPE_TYPE entry offsets overlap actual entry data`; nenhum APK antigo foi renomeado como Fase 6.

## 1.8.0 — Fase 5: Spike 3D de flexões

- Integrado um visor 3D isolado na aba Guia através de `flutter_3d_controller 2.3.0`, com reprodução, repetição e reinício do clip local.
- Adicionado `assets/models/push_up.glb`, personagem humanoide rigged com animação de flexão, proveniente do pacote OpenGym3D.
- O pacote OpenGym3D e o modelo exportado incluem licença MIT; o movimento de origem Mesh2Motion está documentado como CC0. Os avisos foram preservados em `licenses/`.
- O modelo é empacotado no APK e não depende de URL, CDN ou download durante o treino.
- Implementado fallback automático para modo leve com ilustração/estado informativo quando o WebView, asset ou renderer 3D falha.
- Mantida a ilustração vetorial anterior como referência didática, sem tornar o 3D obrigatório para concluir o treino.
- Adicionada a permissão Android mínima `INTERNET` requerida pelo componente WebView do pacote; não foi ativado `usesCleartextTraffic`.
- Adicionado override local de `flutter_inappwebview_android` para substituir a regra ProGuard obsoleta e manter o build compatível com o Gradle atual.
- APK debug ARM64 validado com hash `2c7bc94c05929470900010f03ab23d811d4b96e393474a4a5235a4759c05f403`; o tamanho de debug observado foi elevado, pelo que a próxima validação deve medir release e perfis de qualidade.
- Versão atualizada para `1.8.0+9`; APK ARM64 será gerado como Fase 5.

## 1.7.0 — Fase 4: Microanimação offline de hidratação

- Adicionada uma microanimação vetorial offline na área de hidratação: uma pessoa bebe água enquanto a garrafa recebe um pulso subtil.
- A animação usa apenas `AnimationController`, `CustomPainter` e os tokens visuais existentes, sem WebView, motor 3D, CDN ou dependência nativa adicional.
- A composição mantém um fallback funcional para texto, progresso e botões mesmo que animações sejam desativadas pelo sistema ou por uma futura preferência de acessibilidade.
- O desenho é isolado num `RepaintBoundary` para reduzir o impacto da atualização contínua no restante dashboard.
- Guardada a pesquisa comparativa de Rive, `flutter_3d_controller`, `flutter3d`, Flutter Scene, MediaPipe e Mixamo em `docs/ANIMATION_RESEARCH.md`.
- Esta fase não introduz ainda uma personagem 3D; o spike 3D fica condicionado à validação de assets licenciados, tamanho do APK, FPS, memória e fallback em Android ARM64.
- Versão atualizada para `1.7.0+8`; APK ARM64 será gerado como Fase 4.

## 1.6.0 — Fase 3: Dashboard fitness e modernização UI/UX

- Criado dashboard de visão geral inspirado no modelo visual fornecido: saudação contextual, métricas rápidas, gráfico de atividade, plano recomendado, desafio em foco e recuperação nutricional.
- Reorganizada a navegação para separar Resumo, Treino, Natal, Planos, Stats, Ajustes e Guia.
- Adicionado gráfico vetorial offline de atividade semanal, sem dependências nativas adicionais.
- Mantida a linguagem Liquid Glass com composição assimétrica, hierarquia de cartões e chamadas de ação mais claras.
- O dashboard reaproveita o histórico de treino, XP, streak, planos, desafios e orientações de hidratação/nutrição existentes.
- Versão atualizada para `1.6.0+7`; APK ARM64 será gerado como Fase 3.

## 1.5.0 — Fase 2C: Conquistas e gamificação

- Adicionado sistema persistente de XP, níveis e progresso até ao próximo nível.
- Cada treino concluído atribui XP e atualiza a sequência de dias consecutivos.
- Fases concluídas atribuem 250 XP; desafios concluídos atribuem 100 XP.
- Conclusões são idempotentes: repetir uma conquista não duplica XP.
- Adicionado painel de conquistas na central de Rotinas, com nível, XP, progresso, streak e contador de conquistas.
- Adicionadas ações para marcar planos e desafios como concluídos, com estados visuais verificados.
- Estado guardado localmente através do `SharedPreferences` existente.
- Versão atualizada para `1.5.0+6`; APK ARM64 será gerado como Fase 2C.

## 1.4.0 — Fase 2B: Progressão e desafios

- Criada uma progressão em cinco fases: Fundação Técnica, Volume Progressivo, Força e Densidade, Atleta de Peso Corporal e Performance Pro.
- Cada plano inclui duração, metas semanais, foco, hidratação diária e orientação de nutrição.
- Adicionados cinco desafios independentes: sequência de 7 dias, 100 com qualidade, tempo sob tensão, explorador de variantes e pico da pirâmide.
- A tela Rotinas foi transformada numa central de evolução com cartões premium, metas e início imediato do treino-base de cada plano.
- Versão atualizada para `1.4.0+5`; APK ARM64 será gerado como Fase 2B.

## 1.3.0 — Fase 2A: Guia e hábitos

- Criada a aba Guia com ilustração vetorial de execução perfeita e cues de posição, descida e subida.
- Adicionada biblioteca inicial de variações: clássica, diamante, aberta, inclinada, declinada e pike.
- Adicionado contador de hidratação diário com meta orientativa de 2,2 L e incrementos de 250/500 ml.
- Adicionadas sugestões gerais de nutrição pré/pós-treino e uma opção conservadora de jejum noturno.
- Incluídas salvaguardas explícitas para gravidez, diabetes, menores e histórico de distúrbios alimentares.
- APK desta fase será gerado como `1.3.0+4` para `arm64-v8a`.

## 1.2.0 — Fase 1: motor de treino

- Extraído o anti-duplo-toque para `TouchCounterController`, com cooldown configurável e reset explícito.
- Ligado o ecrã de treino ao controlador testável, evitando lógica de tempo duplicada na UI.
- Adicionados testes unitários para bloqueio no limite do cooldown e reset do contador.
- APK desta fase será gerado para `arm64-v8a` com build incremental `3`.

## 1.1.0 — Fundação premium

- Criado um tema Material 3 centralizado em `lib/core/theme/app_theme.dart`, com paleta OLED azul-noite, acento mint e estados de foco/seleção consistentes.
- Criado `LiquidGlassCard`, componente reutilizável com blur, borda especular e sombra tonal para iniciar a linguagem Liquid Glass sem introduzir dependências externas.
- Atualizado o shell da aplicação para usar o novo tema e a barra de navegação Material 3.
- Corrigido o cronómetro de treino e de pausa para calcular o tempo através de `DateTime`, evitando perder precisão quando a aplicação é minimizada ou sofre atrasos de frame.
- Tornado o botão `-1` seguro: nunca reduz o total abaixo de zero e não altera contagens durante uma pausa ativa.
- Tornada a persistência local tolerante a JSON inválido/corrompido, recuperando para valores predefinidos em vez de bloquear o arranque.
- Adicionados testes unitários iniciais para volume das rotinas e round-trip das preferências.
- O feedback da Fase 0 usa beep/vibração offline; a síntese de voz foi isolada para a fase de áudio porque o plugin atual introduz `jni`/NDK x86-64 e impede builds ARM64 neste ambiente.
- O WakeLock fica reservado para a fase de integrações nativas; a preferência já está presente e persistida, mas a Fase 0 não depende de plugins Android que exigem API 36.

## Validação

O SDK Flutter não está instalado no ambiente de edição atual. Por isso, a validação executada foi estrutural/estática. Num ambiente com Flutter, executar:

```bash
flutter pub get
dart format lib test
flutter analyze
flutter test
```

As funcionalidades ainda previstas no roadmap — proximidade, pose detection, Drift, Health Connect, widgets nativos, IA offline e sincronização social — permanecem separadas para uma fase posterior, evitando simular integrações que ainda não foram configuradas no projeto.
