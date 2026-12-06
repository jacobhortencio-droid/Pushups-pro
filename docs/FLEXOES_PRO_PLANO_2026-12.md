# Flexões Pro | Auditoria e plano de evolução
**06.12.2026 · Android · base 1.9.3 · primeira vaga 1.10.0**

## 1 | Decisão de produto
O Flexões Pro deve ser o treinador de flexões que funciona sem conta, não exige gravar vídeo, dá feedback útil quando vê o movimento e diz quando não o consegue avaliar. A medida de sucesso não é o número de ecrãs: é completar e guardar o treino, perceber o progresso e levar o histórico para outro aparelho. A minha prioridade: dados e fiabilidade, treino e planos, câmara avançada, só depois integrações.

**Já existe:** identidade grafite/lima/violeta, quatro destinos, contagem manual ou por câmara, seleção HD/fluida, ecrã ativo, retoma de treino, histórico e janelas de 7/30/90 dias, rotinas, desafios, CSV e guia 3D. O utilizador confirmou a contagem da 1.9.2 no telemóvel. A 1.9.3 passou análise frontal a 1280 × 720 e teste de ecrã ligado no emulador. Isso não demonstra precisão em pessoas ou todos os aparelhos.

**Primeira vaga implementada:** Hoje com próximo passo e comparação baseada em treinos reais; ação da câmara em destaque quando preferida, sem ligar automaticamente, e passagem para manual; treino livre com pausa configurável; rotina inicial neutra, sem impor o desafio sazonal; formulário e limites de recuperação alinhados; gravação em sequência de definições/rotinas com aviso e repetição em caso de falha; 3D aberto a pedido e guia de enquadramento em vez de jejum; feedback sonoro com nome verdadeiro; ações CI fixadas por SHA e checkout sem credenciais persistentes. Branch de teste; sem merge na main e sem Play Store.

**Prioridades:** P0 bloqueia distribuição estável; P1 próxima vaga; P2 depois de medir; P3 condicionado à procura. Os indicadores abaixo são metas propostas, não medições atuais.

## 2 | Auditoria do que encontrei
- **P0 · Atualizações separadas.** O APK de teste muda o ID entre versões e o Gradle usa assinatura de debug. Esse APK não lê o armazenamento privado anterior. Um upgrade no lugar exige ID e certificado compatíveis. Evidência: android/app/build.gradle.kts e .github/workflows/android-apk.yml.
- **P0 · Falta restauro portátil.** O CSV não restaura preferências, rotinas ou dados de jogo. Histórico, Natal e XP estão num snapshot SharedPreferences, separado do rascunho. A gravação atual protege duplicados, mas não é uma transação de base de dados. Evidência: storage_service.dart, workout_draft_store.dart e stats_screen.dart.
- **P0 · Entrada inválida até à gravação.** Na 1.9.3 era possível criar pausa de 601 s e depois não guardar o treino, porque a recuperação usava limites diferentes. A 1.10.0 corrige a entrada e preserva séries ao normalizar pausas antigas. Fica por fazer recuperação orientada de registos legados estruturalmente corrompidos.
- **P1 · Data atribuída tarde.** A gravação usa data e preferências atuais. Uma repetição de gravação após meia-noite ou troca de definições pode alterar a atribuição. Apagar histórico mantém o rascunho recuperável e o XP; esse rascunho pode voltar a criar um registo. Evidência: main.dart, workout_screen.dart e workout_draft.dart.
- **P1 · Planos incompletos.** Abrir um plano só inicia a rotina inicial e a conclusão pode ser marcada manualmente. Faltam inscrição, agenda, metas por sessão e progresso obtido em treinos efetivos. Evidência: main.dart e routines_screen.dart.
- **P1 · Câmara e custo de dados.** HD e análise partilham um perfil. Um NV21 a 1280 × 720 ocupa cerca de 1,32 MiB antes das cópias e vai até Dart e de volta ao detetor. Há só uma inferência simultânea, mas falta separar preview e análise e medir latência, bateria e aquecimento. A geometria atual vê cotovelo e inclinação do tronco, não toda a técnica.
- **P1 · Definições e honestidade.** A voz era um som de sistema; a preferência de modo não mudava a entrada; a pausa padrão não se aplicava ao treino livre e as gravações não tratavam falha do Android. Corrigidos nesta vaga sem anunciar voz real.
- **P1 · Privacidade não se presume.** A app declara INTERNET, usa SDKs e dependências vendorizadas, e não tem política explícita de backup por tipo de dado. Processar frames no aparelho não implica ausência de métricas SDK, nem ausência de tráfego pelo 3D. Validar manifesto final, tráfego e regras de extração antes de fazer promessas.
- **P2 · UI e escala.** Estatísticas reindexam e ordenam histórico; a UI não tem consultas paginadas. O 3D antes abria ao entrar no Guia e agora é opcional. Faltam perfil em aparelho real e testes de crescimento.

## 3 | Backlog de implementação
### A. Interface, acessibilidade e identidade
- **A01 P1** Primeiro treino em 30–60 s: escolha de modo, teste de enquadramento e retorno manual sem perda.
- **A02 P1** Hoje: retomar rascunho, treino previsto, último treino, comparação semanal e descanso programado.
- **A03 P1** Treino legível à distância: número maior, comandos claros e estados preparação/ativo/pausa/revisão/falha.
- **A04 P1** Resumo editável antes de guardar, com séries, duração, origem e correções identificadas.
- **A05 P1** TalkBack, texto a 200%, alvos ≥48 dp, foco, contraste, movimento reduzido e gráficos com resumo textual.
- **A06 P1** Erros com ação: permissão, lente indisponível, pouca luz, perda de enquadramento, armazenamento e recuperação.
- **A07 P2** Componentes reutilizáveis, temas claro/escuro e paletas acessíveis; uniformizar a variante de português com revisão humana.
- **A08 P2** Localizar PT-AO/PT-PT/PT-BR e depois inglês. Evitar misturar termos de modos e métricas entre ecrãs.

### B. Motor de treino, rotinas e planos
- **B01 P0** Rascunho recuperável, finalização idempotente e ID durável; não duplicar histórico nem XP.
- **B02 P0** Finalização imutável: rotina/variante, metas, modo de contagem, UTC e dia local original. Ensaiar falha/retry e mudança de fuso.
- **B03 P1** Pausa, descanso, recuo, ajuste manual, vibração e revisão final consistentes. Validar passagem entre modos.
- **B04 P1** Criar, editar, duplicar, arquivar e ordenar rotinas; pausa herdada ou personalizada por série e modelos versionados.
- **B05 P1** Plano com inscrição, datas, dias de descanso, metas por sessão e adaptação; começar por um plano completo.
- **B06 P1** Desafios sazonais renováveis em vez de datas fixas no binário; separar desafios pessoais de comunidade.
- **B07 P2** Séries por tempo, objetivos livres, cadência e EMOM; interrupções, alarmes e feedback testados.
- **B08 P2** Voz real em português com seleção de voz instalada e fallback claro, sem baixar outra voz sem consentimento.
- **B09 P2** Variantes parede, apoio elevado, joelhos e chão; instrução e calendário por variante, modo manual sempre funcional.
- **B10 P2** Sugestão ajustável de carga com histórico e esforço opcional; mostrar dados usados, sem alegação clínica.

### C. Câmara e qualidade técnica
- **C01 P1** Laboratório de enquadramento: teste lateral de luz, posição e visibilidade, sem guardar imagem.
- **C02 P1** HD de preview com análise nativa de resolução menor e adaptativa. CameraX descarta frames obsoletos e só envia sinais necessários ao Flutter.
- **C03 P1** Diagnóstico de falta de frames, lente, orientação e resolução efetiva; retoma limpa após pausa ou troca de app.
- **C04 P2** Calibração personalizada offline da posição alta/baixa por variante, com reset e retenção mínima de parâmetros.
- **C05 P2** Repetição explicada: parcial, válida ou sem avaliação por confiança; mostrar o critério, não uma nota opaca.
- **C06 P2** Guia de cadência e amplitude, sobreposição opcional do lado que o modelo vê e revisão de qualidade local.
- **C07 P2** Perfil economia e troca assistida de resolução quando a latência ou temperatura sobem; comparar métricas de preview e de análise.
- **C08 P2** Testes frontal/traseira, ângulos, roupas, pouca luz, oclusão, várias pessoas e sessão vazia, sem reconhecimento facial.
- **C09 P3** Replay de vídeo apenas se houver necessidade e adesão explícita, com retenção local e apagamento. Não requisito do produto.
- **C10 P3** Relógio/sensores em piloto, sem misturar eventos de fontes diferentes nem duplicar repetições.

### D. Progresso, portabilidade e dados
- **D01 P0** Exportar/importar JSON versionado por seletor de ficheiros; explicar diferença entre restauro e CSV.
- **D02 P0** Mostrar prévia de dados e conflitos antes de importar; limites de tamanho/esquema, deduplicação, recuperação e origem intocada.
- **D03 P1** SQLite com transações e migração em duas etapas; verificar legado e manter cópia antes de remover. Índices e paginação.
- **D04 P1** Calendário, marcas por variante, volume e consistência; comparar semanas, não modalidades incompatíveis.
- **D05 P1** Filtros por modo, plano, variante e período; legenda acessível e tabela quando o gráfico não for suficiente.
- **D06 P1** Alterar/apagar sessão de modo explícito e recalcular efeitos relacionados. Tratar rascunho e legado quando se apagam dados.
- **D07 P2** Diário privado de cadência/amplitude, com tamanho da amostra e limites. Exportar dados sem rostos e sem upload automático.
- **D08 P2** Cartão de evolução partilhável com informação escolhida pelo utilizador e sem resultados de terceiros.

### E. Segurança, privacidade e release
- **E01 P0** IDs estáveis beta/produção, chaves separadas e protegidas; verificar pacote, assinatura e atualização no lugar com dados.
- **E02 P0** Cópia portátil antes da mudança de ID. Plano de rollback e beta isolada; nunca publicar APK assinado com debug.
- **E03 P1** Política explícita de backups e transferência para API anteriores e posteriores a 31; política de retenção e apagamento.
- **E04 P1** Câmara por ação do utilizador, sem microfone ou vídeo gravado por defeito; opt-in para dados opcionais.
- **E05 P1** Auditoria de manifesto, serviços exportados, tráfego e métricas SDK; não abrir cleartext global para o 3D.
- **E06 P1** Ficheiros robustos e sistema de seleção nativo; validação em camadas, escrita atómica e neutralização de fórmulas no CSV.
- **E07 P1** CI com PR read-only, inventário SBOM/licenças, revisão de forks vendorizados e segredos fora dos logs. Fixar Actions por commit.
- **E08 P1** Testes de release no APK/AAB real, lint, análise, manifestos, arranque, R8, detetor e upgrade com dados.
- **E09 P1** Checklist OWASP MASVS para armazenamento, plataforma, código e privacidade. Não equivale a certificação.
- **E10 P2** Cópia cifrada opcional, com recuperação compreensível e chaves protegidas. Não condicionar o treino a cloud.
- **E11 P3** Se houver conta/sync: consentimento, exportação/apagamento, sessões revogáveis, regras de conflito, rate limits e recuperação.

### F. Desempenho, qualidade e integrações
- **F01 P0** Conservar testes dos construtores de WorkManager/ML Kit e pipeline de análise do Android de release.
- **F02 P1** Perfis de arranque/frames/memória em três classes de aparelho e série de 20 min; testar modo avião e aquecimento.
- **F03 P1** Extrair lógica de treino da UI por etapas, com controlador e armazenamento por interfaces. Não reescrever tudo de uma vez.
- **F04 P1** Cache de estatísticas por revisão de histórico, queries por data e 10 000 entradas sintéticas para desempenho.
- **F05 P1** Sem fila de frames; libertar buffers em todas as saídas. Medir separadamente fluidez do preview e do reconhecimento.
- **F06 P2** Diagnóstico voluntário sem imagem, pontos anatómicos, histórico ou ID pessoal; manter dados no aparelho por defeito.
- **F07 P2** Lembretes configuráveis, pausáveis e sem alarme exato quando não necessário; widgets e atalhos sem histórico no ecrã bloqueado.
- **F08 P2** Health Connect voluntário, primeiro escrever sessões com IDs idempotentes. Não usar pull-up para flexões; verificar representação antes de publicar repetições.
- **F09 P3** Wear OS, comandos sem mãos e catálogo de programas depois de provar estabilidade. Contagem e treino base não exigem relógio.
- **F10 P3** Programas/personalização premium opcionais. Adiar anúncios, rede social, ranking, cloud e treinador generativo até demonstrar procura e capacidade de suporte.

## 4 | Sete ferramentas distintivas
1. **Laboratório de Câmara:** ajuda de 10 segundos, com sinal de prontidão e indicação de lente/luz.
2. **Repetição Explicada:** veres por que não contou, corrigires sem perder a série e não receberes “certeza” quando o modelo não viu.
3. **Calibração por Variante:** referências próprias para parede, inclinação, joelhos e chão, sem gravar vídeo.
4. **Treino sem Mãos, sem Conta:** contagem, feedback por voz instalada e vibração, ecrã legível à distância.
5. **Plano Ajustável e Justificável:** agenda real, sugestão com motivo e alternativa manual.
6. **Cofre de Progresso:** portabilidade local, prévia de importação e histórico auditável, sem fornecedor obrigatório.
7. **Cartão de Evolução Privado:** só as métricas escolhidas, sem rosto ou partilha automática.

“Distintiva” significa a combinação própria do Flexões Pro, não exclusividade mundial. PushFit já anuncia câmara, profundidade, voz e relógio; Nike oferece programas por fases. O nosso diferencial é a experiência em português, orientada à privacidade, calibração e incerteza explícita.

## 5 | Vagas e dependências
### 1. Beta 1.10: remover atrito e erros reais
Hoje e treino mais claros, preferências respeitadas, gravação verificada, rotinas recuperáveis e guia mais leve. Validar começo manual/câmara, rotina e lettering 200%. Separada, sem publicar nem substituir instalações existentes.
### 2. Dados recuperáveis e beta sustentável
Fechar exportação/importação local e prova de restauro; corrigir conclusão imutável e exclusões; só então adotar ID/chave estáveis. Testar duas versões consecutivas com histórico e rascunho e uma reinstalação com restauro. Fazer protótipo SQLite em paralelo após ter o formato de saída; conservar dados legados até validar.
### 3. Treino e planos completos
Controlador de estados, resumo, rotinas editáveis e um plano curto com sessões reais; depois calendário, filtros e testes de acessibilidade. Não expandir catálogo antes de provar um plano.
### 4. Câmara Pro
Separar preview/análise, medir no mesmo equipamento antes/depois; primeiro preflight, depois calibração e técnica em variantes validadas. Não promover modos com falsos positivos ou calor pior.
### 5. Integrações
Atalhos e lembretes, Health Connect voluntário e piloto Wear OS. Decidir serviços pagos/cloud com procura comprovada e avaliação de privacidade. As vagas têm critérios de saída, não datas prometidas.

## 6 | Arquitetura e critérios de saída
- Flutter para interface; controlador separado recebe eventos de manual/câmara e governa preparação, treino, pausa, revisão, gravação e recuperação. Relógio monotónico enquanto ativo, prazo de parede só para restauro. O repositório usa o mesmo ID imutável e preserva a data original.
- O preview CameraX é independente da análise. Fechar ImageProxy em todas as saídas e enviar somente resultados úteis; o Flutter renderiza e permite manual. O GitHub distribui artefactos; só adicionar servidor se uma função o justificar.
- **Dados:** zero perda/duplicação nos cenários testados (crash ao finalizar, importação repetida, troca de fuso, recuperação após excluir, mudança de modo). Ensaiar migração interrompida e 10 mil entradas.
- **Câmara:** pelo menos três classes físicas e conjunto rotulado com consentimento ou sintético. Metas propostas: precisão e revocação ≥95% no conjunto suportado, ≥90% por cenário com amostra suficiente, p95 de feedback ≤300 ms. Testar cenários sem pessoa, oclusão, roupa, luz e lente. Publicar amostra e falsos positivos, não só uma percentagem.
- **UI:** objetivo de arranque frio p95 ≤2,5 s em equipamento intermédio definido; referência de frame de 16,7 ms a 60 Hz; 320 dp, texto 200%, TalkBack e caminho manual sem conceder câmara.
- **Privacidade:** treinos nucleares no modo avião; verificar manifesto e tráfego do APK real e que não grava/envia imagens por padrão. Não confundir inferência local com zero telemetria do SDK.
- **Lançamento:** assinatura, pacote, ABI e versão conferidos; upgrade com dados, arranque, detector e teste ARM físico. Emulador sem pessoa comprova o pipeline, não a precisão. Manter main e loja intactas até critérios e aprovação aplicáveis.

## 7 | Referências
- [Google ML Kit Pose em Android](https://developers.google.com/ml-kit/vision/pose-detection/android) e [CameraX: análise](https://developer.android.com/media/camera/camerax/analyze).
- [Android: assinatura](https://developer.android.com/studio/publish/app-signing), [atualizações](https://developer.android.com/google/play/app-updates) e [backup](https://developer.android.com/identity/data/autobackup).
- [OWASP MASVS](https://mas.owasp.org/MASVS/), [GitHub Actions: uso seguro](https://docs.github.com/en/actions/reference/security/secure-use) e [divulgação de dados ML Kit](https://developers.google.com/ml-kit/android-data-disclosure).
- [Flutter arquitetura](https://docs.flutter.dev/app-architecture/guide), [acessibilidade](https://docs.flutter.dev/ui/accessibility/accessibility-testing), [profiling](https://docs.flutter.dev/cookbook/testing/integration/profiling) e [Android Macrobenchmark](https://developer.android.com/topic/performance/benchmarking/macrobenchmark-overview).
- [Health Connect: gravar dados](https://developer.android.com/health-and-fitness/health-connect/write-data) e [ExerciseSegment](https://developer.android.com/reference/androidx/health/connect/client/records/ExerciseSegment).
- Mercado, a partir do que os fornecedores anunciam: [PushFit](https://apps.apple.com/gb/app/pushfit/id551162217) e [Nike Training Club](https://www.nike.com/pt/ntc-app).
