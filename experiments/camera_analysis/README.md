# Pré-visualização e análise com tamanhos distintos

O Flexões Pro usa o plugin Camera2 vendorizado. A superfície que mostra a
imagem e a configuração selecionada pela câmara ficam intactas. Para o
caminho NV21 no Android, o conversor pode produzir a imagem de análise com
metade da largura e altura antes de enviar os bytes ao Flutter. O canal
Flutter → ML Kit recebe também só o tamanho novo.

- Só reduz dimensões divisíveis por quatro, dentro do limite de trabalho,
  e quando o resultado mantém pelo menos 480 × 360 (ou na orientação
  inversa), seguindo a [orientação oficial do ML Kit](https://developers.google.com/ml-kit/vision/pose-detection/android).
  Isto é um piso do fotograma, não uma garantia de que a pessoa aparece
  suficientemente grande para uma deteção precisa.
- Usa a média de cada quadrado 2 × 2 em Y/U/V, respeita a largura de linha e
  o espaçamento entre pixels, e mantém o enquadramento. RGB, JPEG e YUV sem
  conversão para NV21 não usam este caminho. Resoluções pequenas e layouts
  sem bytes suficientes para reduzir seguem o conversor anterior.
- Uma captura 1280 × 720 pode enviar NV21 640 × 360: 345 600 bytes em vez de
  1 382 400 por fotograma. São 75% menos bytes de análise nesse exemplo,
  não 75% menos CPU, bateria ou calor. Não há mudança de resolução do
  sensor, de Camera2 para CameraX, gravação ou upload.
- Correr `bash experiments/camera_analysis/run_host_checks.sh` para testar o
  conversor com fotogramas sintéticos. O teste Flutter simula uma câmara HD
  e comprova as dimensões/bytes entregues ao canal de pose. Validar em
  aparelho a precisão a várias distâncias, luz, lentes e rotações antes de
  anunciar ganhos. A redução de caudal do sensor fica para outra fase.

A seleção Android ficou disponível no menu de qualidade da câmara. “Análise
em detalhe” é o modo anterior, integral e predefinido. “Análise mais leve”
pede o formato NV21 e habilita o conversor desta experiência quando as
dimensões permitem. Se o modo leve falhar na abertura, tenta novamente na
mesma resolução de pré-visualização, sem usar a redução. As escolhas de
análise e pré-visualização são independentes; reaplicar uma não altera a
outra num aparelho que suporta ambos os modos.
