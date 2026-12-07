# Arquitetura atual
Flutter concentra shell, telas e domínio de treino em Dart; Android oferece a câmara, ML Kit, ecrã ativo e o seletor de documentos. O módulo de contagem recebe estimativas de pose e admite modo manual. O histórico final, XP e Natal estão no snapshot local de treino; o rascunho e as preferências vivem separadamente. A persistência permanece baseada em SharedPreferences, não é ainda uma base de dados transacional.

A cópia JSON v1 inclui somente treinos concluídos, com IDs estáveis. LegacyTrainingCsv reconhece o CSV histórico e gera IDs determinísticos por linha e ocorrência. TrainingBackup valida e combina entradas sem substituir dados locais. A UI mostra nova prévia se o histórico mudou durante a confirmação; importações aceites usam a mesma fila da gravação de treinos. As duas entradas têm limite de 4 MiB. O Android usa concessões de URI temporárias do seletor do utilizador e I/O fora da UI. Um documento externo parcialmente escrito após uma falha não é considerado uma cópia válida.

Os fotogramas são usadas para contagem, não incluídas no ficheiro. O APK beta mantém ID diferente por versão, para preservar outras instalações; atualizar no lugar exige migração e certificado estável.

O guia 3D Android usa uma única WebView opcional com documentos e modelos empacotados, pedidos intercetados por uma lista fixa e ciclo de vida ligado à variante selecionada. A contagem e a alternativa 2D não dependem da WebView. O motor JS existente continua fixado via assets de `flutter_3d_controller`, sem usar o widget nem o servidor desse pacote.

A estimativa opt-in de cadência observa amostras da câmara e transições já decididas pelo contador; não condiciona o treino. A janela transitória guarda apenas tempos e contadores e invalida-se em descontinuidades. O guia visual, a estimativa e o registo do treino não partilham lógica de aceitação.
