# Arquitetura atual
Flutter concentra shell, telas e domínio de treino em Dart; Android oferece a câmara, ML Kit, ecrã ativo e o seletor de documentos. O módulo de contagem recebe estimativas de pose e admite modo manual. O histórico final, XP e Natal estão no snapshot local de treino; o rascunho e as preferências vivem separadamente. A persistência permanece baseada em SharedPreferences, não é ainda uma base de dados transacional.

A cópia JSON v1 inclui somente treinos concluídos, com IDs estáveis. LegacyTrainingCsv reconhece o CSV histórico e gera IDs determinísticos por linha e ocorrência. TrainingBackup valida e combina entradas sem substituir dados locais. A UI mostra nova prévia se o histórico mudou durante a confirmação; importações aceites usam a mesma fila da gravação de treinos. As duas entradas têm limite de 4 MiB. O Android usa concessões de URI temporárias do seletor do utilizador e I/O fora da UI. Um documento externo parcialmente escrito após uma falha não é considerado uma cópia válida.

Os fotogramas são usadas para contagem, não incluídas no ficheiro. O APK beta mantém ID diferente por versão, para preservar outras instalações; atualizar no lugar exige migração e certificado estável.

O guia 3D Android usa uma única WebView opcional com documentos e modelos empacotados, pedidos intercetados por uma lista fixa e ciclo de vida ligado à variante selecionada. A contagem e a alternativa 2D não dependem da WebView. O motor JS existente continua fixado via assets de `flutter_3d_controller`, sem usar o widget nem o servidor desse pacote.

A estimativa opt-in de cadência observa amostras da câmara e transições já decididas pelo contador; não condiciona o treino. A janela transitória guarda apenas tempos e contadores e invalida-se em descontinuidades. O guia visual, a estimativa e o registo do treino não partilham lógica de aceitação.

A política de admissão de repetições no Dart está separada em `RepInputController`. Ela recebe um instante da sessão e mantém a janela de troca de origem e o bloqueio de toque. O ecrã decide se o treino está em pausa ou se a origem ativa é a câmara; o detetor decide se o movimento foi completo. A política não escreve dados, não fala com a câmara e não altera etapas nem séries.

A autorização da retoma automática da lente termina se a app perder o foco antes de reconhecer a posição inicial da série seguinte. A rota muda imediatamente a autorização e invalida resultados dessa abertura; a câmara consulta a autorização antes de abrir ou aceitar fotogramas, mesmo antes de a interface redesenhar.

- Atualizações Android: consulta e transferência explícitas em Flutter; cache privada, revalidação e entrega ao instalador na ponte Kotlin. A permissão e o fornecedor de ficheiros só entram numa variante release sideload opt-in.
