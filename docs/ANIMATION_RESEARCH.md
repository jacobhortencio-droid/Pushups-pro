# Pesquisa de animação — Flexões Pro

**Data:** 2026-12-04  
**Objetivo:** selecionar uma arquitetura realista para animações de flexões, hidratação e futura análise de postura, mantendo Android ARM64, Flutter 3.50.1, offline-first e fallback em aparelhos modestos.

## Decisão arquitetural

A aplicação deve manter o núcleo funcional totalmente independente de 3D, câmera e rede. Treino, contagem, cronómetros, hidratação, acessibilidade e conclusão de fases devem continuar a funcionar apenas com widgets Flutter, `CustomPainter` e assets locais.

A recomendação faseada é:

1. **Base estável:** widgets Flutter e animações convencionais para o fluxo de treino e o fallback universal.
2. **Hidratação:** microanimação 2D local, preferencialmente Rive quando houver um asset `.riv` validado; nesta primeira camada, usar `CustomPainter` para não introduzir dependências nem assets externos. O desenho deve degradar para ícones/texto sem bloquear o aviso.
3. **Demonstração 3D:** spike isolado atrás de um contrato como `ExerciseDemoRenderer`, usando inicialmente `flutter_3d_controller` com um único GLB local, personagem rigged e clip pré-produzido de flexão. Sem CDN, sem FBX em runtime, sem IK/física presumidos.
4. **Análise futura:** módulo independente com MediaPipe Pose Landmarker, começando pelo modelo Lite e CPU, para landmarks, ângulos, máquina de estados e feedback de postura. Não misturar esta funcionalidade com o renderer 3D.
5. **Fallback:** seleção por capability check, erro de carregamento ou perfil de qualidade. Alternativas: ilustração vetorial, poster, sequência local pré-renderizada ou vídeo local. O 3D nunca é requisito para iniciar ou concluir um treino.

## Comparação das opções

### `flutter_3d_controller`

É a melhor opção para o primeiro spike 3D porque documenta carregamento local de GLB/glTF/OBJ e controlo de animações por nome, loop, pausa, reset e stop. Usa o Google `model-viewer` através de WebView, o que reduz o trabalho de renderer, mas acrescenta `flutter_inappwebview`, dependência do Android System WebView e superfície de manutenção. A documentação confirma Android e minSdk 21, mas não garante desempenho em todos os aparelhos ARM64.

**Uso recomendado:** protótipo offline com um GLB pequeno e otimizado, com profiling real. Não escolher para análise de postura, geração de movimento ou FBX sem conversão/teste.

**Riscos:** decoders Draco/KTX2 podem exigir configuração local; exemplos podem sugerir CDN; tamanho do APK e FPS não são publicados; a versão deve ser pinada e validada em Flutter 3.50.1.

### `flutter3d`

É um motor Flutter mais completo, com glTF/GLB, skinning, animação, IK, LOD e backends Impeller/CPU. O código é MIT e a arquitetura é interessante para uma experiência 3D avançada.

**Decisão:** adiar. A linha é pré-1.0, há pipeline de conversão e dependências coordenadas, e não existe uma matriz pública de desempenho para Android ARM64. Pode ser reavaliado após o spike simples.

### Flutter Scene / Flutter GPU

A integração oficial demonstra importação de glTF animado e renderização de cena 3D. Contudo, Flutter Scene continua em estado preview/pré-1.0, depende de Impeller/Flutter GPU e recomenda versões experimentais do Flutter em parte da documentação.

**Decisão:** não colocar no caminho principal agora. É uma aposta futura, não uma dependência segura para a base instalada atual.

### Rive Flutter

É uma excelente opção para microanimações 2D interativas com state machines, inputs e data binding. Ficheiros `.riv` podem ser empacotados offline e o runtime tem licença MIT. A documentação Flutter consultada não confirma que uma pessoa 3D realista esteja disponível no runtime Flutter.

**Uso recomendado:** hidratação, conquistas, feedback de treino e onboarding. Usar um `.riv` local validado e manter fallback Flutter/CustomPainter. Confirmar renderer, versão, splash do plano utilizado e licenças dos assets antes de distribuir.

### MediaPipe Pose Landmarker

É a opção mais forte para uma fase de análise de postura. O task produz 33 landmarks corporais, incluindo coordenadas 3D de mundo, visibilidade e presença, e suporta imagem, vídeo e live stream. O modelo Lite e CPU devem ser o baseline para aparelhos modestos.

**Decisão:** fase posterior. A integração exige câmera/frames/timestamps, SDK mínimo documentado e uma estratégia de privacidade. MediaPipe não fornece avatar 3D nem animação de flexão; esses componentes continuam separados.

### Mixamo

É uma fonte prática para obter personagem humanoide rigged e animações. A FAQ da Adobe declara uso royalty-free em projetos pessoais, comerciais e sem fins lucrativos, mas o asset e os termos devem ser registados individualmente.

**Uso recomendado:** autoria/download fora da app. Exportar e converter para GLB/glTF antes de empacotar. Mixamo não é SDK nem runtime e não deve ser uma dependência em tempo de execução.

## Plano de fases

### Fase 4 — microanimação de hidratação

Criar uma animação local leve de uma pessoa a beber água, integrada no aviso de hidratação, com `CustomPainter` ou Rive quando o asset estiver validado. A animação deve ter estados `idle`, `drink`, `completed` e `snoozed`, respeitar `TickerMode`, não bloquear a notificação e oferecer fallback estático. Gerar APK ARM64 e medir regressões.

### Fase 5 — spike 3D

Preparar um personagem humanoide licenciado e um clip de flexão. Integrar um único GLB local via `flutter_3d_controller`, com carregamento, loop, pausa, reset, perfil de qualidade e fallback. Testar offline e em aparelhos ARM64 representativos.

Para este spike foi selecionado o `push_up.glb` distribuído pelo repositório [OpenGym3D](https://github.com/AssiamahS/opengym3d). O pacote publicado contém um modelo humanoide rigged com animação de flexão e declara licença MIT para o pack; a fonte Mesh2Motion usada para o movimento está acompanhada de licença CC0. Os ficheiros de licença foram copiados para `licenses/`, e o SHA-256 do GLB integrado é `71308ea9b76e1de0aa079c51314f1c9d6c2977f068664c4e8d0c001b8b3681fe`.

O primeiro build revelou que `flutter_inappwebview_android 1.1.3` usa a regra ProGuard antiga `proguard-android.txt`, rejeitada pelo Gradle atual. O projeto passou a usar uma cópia local versionada do plugin em `third_party/flutter_inappwebview_android`, com `proguard-android-optimize.txt`. O APK debug ARM64 foi então gerado com sucesso; o tamanho observado foi elevado em modo debug, portanto a promoção do 3D exige uma medição release antes da distribuição.

### Fase 6 — decisão e endurecimento 3D

Promover 3D apenas se o build release, primeiro frame, FPS, memória, temperatura, tamanho do APK e fallback forem aceitáveis. Caso contrário, manter poster/frames/vídeo local como experiência oficial.

### Fase 7 — análise de postura

Integrar MediaPipe Pose Landmarker Lite/CPU em módulo separado. Implementar visibilidade, orientação lateral, suavização, máquina de estados, limiares, frames descartados e feedback. Documentar consentimento, métricas e comportamento offline.

## Critérios de aceitação

- O treino completo continua a funcionar sem rede e sem renderer 3D.
- Um erro de asset, WebView, Rive ou câmera nunca impede o treino.
- O APK release ARM64 é medido antes/depois de cada dependência.
- Assets, modelos, texturas, animações, fontes e HDRIs têm inventário e licença própria.
- Decoders e modelos ficam locais; não depender de CDN, URL ou cleartextTraffic em produção.
- Dependências experimentais ficam pinadas e protegidas por feature flag.
- A experiência acessível mantém texto, estados sem cor e controlos sem animação.

## Contagem de flexões sem usar o queixo

O sensor de proximidade do telefone não é uma boa solução. No Android ele foi pensado principalmente para detetar quando o rosto está próximo do ecrã durante uma chamada. Alguns aparelhos devolvem apenas `near/far`, outros devolvem centímetros, e o alcance típico varia por dispositivo; a documentação indica que o estado distante costuma ser superior a 5 cm. Isso não mede a distância do peito ao chão e não acompanha o corpo durante uma flexão. [15]

O acelerómetro e o giroscópio podem reconhecer padrões de movimento, mas só são úteis se o telefone estiver preso ao corpo ou colocado numa posição muito controlada. Um telefone pousado no chão não fornece uma medida fiável da altura do peito. A integração também ficaria dependente da orientação, do local onde o aparelho é colocado e de filtros para remover gravidade e ruído. [16]

A solução recomendada é usar a câmera em visão lateral ou a cerca de 45 graus. O detector deve acompanhar ombro, cotovelo, punho, anca, joelho e tornozelo, em vez do queixo. MediaPipe Pose Landmarker fornece 33 landmarks 3D, coordenadas normalizadas e coordenadas de mundo, além de `visibility` e `presence`, e foi desenhado para análise de postura e movimentos em imagens, vídeo e streams de câmera. [17]

O contador deve usar uma máquina de estados com histerese:

1. **Preparado:** confirmar que existe uma pessoa, que o perfil é lateral/oblíquo e que ombro, cotovelo, punho e anca têm confiança suficiente.
2. **Em cima:** calcular o ângulo ombro–cotovelo–punho. Uma extensão próxima de 155–170 graus pode marcar a posição superior, com limiares calibráveis por utilizador.
3. **Em baixo:** aceitar a repetição quando o ângulo do cotovelo descer para uma faixa configurável, por exemplo 70–105 graus, e o corpo continuar alinhado entre ombro e anca. Não exigir contacto com o chão.
4. **Concluída:** contar apenas quando a pessoa regressar à posição superior. Um cooldown temporal, suavização e exigência de sequência cima → baixo → cima evitam contagem dupla.

Para aparelhos modestos, o pipeline deve analisar uma resolução mínima próxima de 480×360, limitar a taxa de inferência e descartar frames antigos quando o processamento ficar atrasado. O CameraX documenta `KEEP_ONLY_LATEST` como estratégia apropriada para manter baixa latência em análises que não conseguem acompanhar todos os frames. [18] Como alternativa Android mais simples, o ML Kit Pose Detection também acompanha 33 landmarks em modo de stream e oferece fallback CPU; a documentação publica um impacto aproximado de 10,1 MB para o SDK rápido, mas a API está em beta. [19]

O telefone deve ficar apoiado a uma distância suficiente para enquadrar o corpo inteiro, com boa iluminação e sem pessoas adicionais no campo de visão. A primeira versão deve mostrar um guia de posicionamento, indicador de confiança e modo manual de reserva. A inferência pode ser local, sem enviar imagens para um servidor, mas a app deve pedir permissão de câmera, explicar o processamento e permitir desligá-lo.

## Skills e agentes encontrados

A pesquisa de skills verificadas nos repositórios consultados não encontrou uma skill específica já pronta para animação fitness/Flutter 3D. As fontes verificadas apontam para uso de agentes de programação generalistas com instruções especializadas, combinados com documentação oficial dos runtimes. Para este projeto, é mais seguro manter as decisões de arquitetura e licenciamento no repositório do que importar uma skill não específica.

## Referências

[1]: https://pub.dev/documentation/flutter_3d_controller/latest/ "Flutter 3D Controller API documentation"
[2]: https://pub.dev/packages/flutter_3d_controller "Flutter 3D Controller package"
[3]: https://github.com/m-r-davari/flutter_3d_controller "Flutter 3D Controller repository"
[4]: https://flutter.dev/blog/getting-started-with-flutter-gpu "Getting started with Flutter GPU"
[5]: https://pub.dev/packages/flutter3d "flutter3d package"
[6]: https://github.com/pleiondev/flutter3d "flutter3d repository"
[7]: https://rive.app/docs/runtimes/flutter/flutter "Rive Flutter runtime"
[8]: https://github.com/rive-app/rive-flutter "Rive Flutter repository"
[9]: https://rive.app/pricing "Rive pricing and runtime terms"
[10]: https://ai.google.dev/edge/mediapipe/solutions/vision/pose_landmarker "MediaPipe Pose Landmarker"
[11]: https://github.com/google/flutter-mediapipe "Google Flutter MediaPipe repository"
[12]: https://www.mixamo.com/ "Adobe Mixamo"
[13]: https://helpx.adobe.com/creative-cloud/faq/mixamo-faq.html "Mixamo FAQ"
[14]: https://developer.android.com/ndk/guides/abis "Android ABIs"
[15]: https://developer.android.com/develop/sensors-and-location/sensors/sensors_position "Android position and proximity sensors"
[16]: https://developer.android.com/develop/sensors-and-location/sensors/sensors_motion "Android motion sensors"
[17]: https://developers.google.com/edge/mediapipe/solutions/vision/pose_landmarker "MediaPipe Pose Landmarker"
[18]: https://developer.android.com/media/camera/camerax/analyze "CameraX ImageAnalysis"
[19]: https://developers.google.com/ml-kit/vision/pose-detection/android "ML Kit Pose Detection for Android"
