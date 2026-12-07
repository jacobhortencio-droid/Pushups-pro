# Flexões Pro: força com peso corporal + salto à corda

**Estado:** plano de produto e arquitetura; ainda não é funcionalidade instalada. Base Flexões Pro `22496048c04a6f6a8d13b647d6a5272ad9d039d7`. Referência GymMane `363ff5e5a56169bdf5335bb75b16c151aa69258f`.

**Primeiro incremento:** o motor em `lib/models/hybrid_session.dart` distingue blocos, pausa com relógio monotónico, recusa comandos antigos e regista cada resultado em memória. O circuito ainda não tem interface, armazenamento, integração Android nem APK.

## Decisão de produto

Evoluir a aplicação que já existe, sem mudar por agora o nome, ID do pacote, assinatura ou canal de atualização. Um treino híbrido é **uma sessão com blocos de força e corda**, não duas apps ou dois separadores sem relação. Manter o percurso rápido para quem só quer fazer flexões. Treinar e consultar o histórico sem ligação; não confundir isto com ausência de rede em builds com atualizador. Não criar conta, backend, telemetria ou sincronização para este percurso.

## GymMane: o que vale a pena adaptar

| Referência observada | Aplicação original no Flexões Pro | Prioridade |
| --- | --- | --- |
| Rotinas, circuitos por tempo/rondas, progressões e semanas leves | Modelo por blocos; alternar exercícios por repetições, isometria por tempo e corda; sugerir a próxima variante sem alterar o plano automaticamente. | P0 motor; P1 sugestões |
| Biblioteca com instruções, filtros e locais/equipamento | Catálogo curto e bem ilustrado; filtros por dificuldade, material e categoria. Começar em «sem material» e «com corda»; barra de elevações só onde disponível. | P0 catálogo; P1 filtros e locais |
| Mapa corporal interativo | Seletor próprio por padrão de movimento e zona (empurrar, puxar, pernas, core); alternativa por lista acessível. Corda entra como condicionamento, não como grupo muscular. | P2 |
| Cronómetro, sessão retomável e sinais sonoros/voz | Usar a experiência local já existente, guardando o ponto do circuito; pré-aviso na transição e alternativa visual/háptica. Notificação e ecrã bloqueado só após ensaio Android, sem abrir a câmara em segundo plano. | P0 retoma; P1 notificação |
| Calendário, recordes, notas e resumo partilhável | Métricas úteis por modalidade e variante, último resultado visível durante o treino, partilha voluntária sem expor dados por defeito. | P1 |
| Exportação, backup e importação | Manter leitura de cópias antigas e evolução versionada para novos treinos. Testar prévia, duplicados, dados inválidos e ida/volta, sem prometer exportar rascunhos ou XP pelo formato antigo. | P0 compatibilidade; P1 exportação híbrida |
| Widgets e sistemas de saúde | Widget «Treino de hoje» só depois de provar o percurso principal. Avaliar permissões e utilidade de Health Connect/Wear OS sem os tornar requisitos. | P2 |

O [repositório](https://github.com/InlitX/GymMane), a [demonstração oficial](https://inlitx.github.io/GymMane/) e o [commit de progressões](https://github.com/InlitX/GymMane/commit/363ff5e5a56169bdf5335bb75b16c151aa69258f) mostram boas referências, incluindo modelos por níveis para empurrar, puxar e agachar. Não precisamos de nutrição, calculadoras de discos/1RM, fotos corporais, NFC, servidor próprio ou integrações múltiplas para provar esta proposta. Sem copiar lógica, catálogo, animações, texto ou identidade: o código tem [GPL-3.0-only e atribuição adicional](https://github.com/InlitX/GymMane/blob/main/ADDITIONAL_TERMS.md), e [a arte tem licença separada](https://github.com/InlitX/GymMane/blob/main/CREDITS.md).

## Percurso inicial

- **Hoje:** «Força», «Corda» e «Circuito híbrido»; manter «Flexões» como atalho. Se houver sessão por retomar, dá-lhe prioridade.
- **Treino:** uma ação em foco, número grande, bloco atual e indicação do seguinte. O ritmo da corda é guiado por sinal visual/sonoro; estado de descanso distinto do de esforço, inclusive sem cor. Movimento reduzido, texto grande e TalkBack. Os guias devem ilustrar técnicas, não atrasar o arranque.
- **Exemplo de circuito:** flexões → corda cronometrada → agachamentos → descanso, com rondas configuráveis. O utilizador pode pausar, saltar um bloco ou trocar por alternativa; o histórico regista o que aconteceu e não apenas o que estava planeado.
- **Corda:** na primeira versão, cronómetro, intervalos, rondas, descanso, batida opcional e saltos introduzidos voluntariamente no fim de cada bloco. Tempo ativo e saltos declarados ficam separados; cadência-alvo não é medição. Não apresentar como contagem automática, nem inferir calorias. Possibilidade de treino silencioso.

## Fases e critérios de saída

1. **P0 · Proteger a base** — Impacto e risco altos; esforço médio. Criar fixtures de treino concluído e rascunho antigos. Preservar IDs, variantes, XP e compatibilidade de leitura; provar operação reversível e não sobrescrever dados legados ao iniciar o modo novo. Validação de retenção do atualizador vai em paralelo; o ensaio [47830378979](https://github.com/jacobhortencio-droid/Pushups-pro/actions/runs/47830378979) não chegou à substituição.
2. **P0 · Modelo e executor de blocos** — Impacto alto; esforço médio; risco médio. Identidades estáveis de exercício/variante, unidades explícitas (repetições, duração e saltos declarados), origem do registo e tempos efetivos. Separar plano de resultado. Separar câmara e sinais da máquina de estados (pronto, esforço, descanso, pausa, conclusão). O caminho de flexões atual não é removido nem reaproveitado à força. Testes com relógio injetado: pausa não debita segundos; a mesma transição não duplica bloco ou sessão; retoma não reabre a lente sem autorização válida; modo avião e falha de gravação não apagam o treino.
3. **P0 · Percurso vertical instalável** — Impacto alto; esforço médio; risco médio. Circuito de referência com flexões, corda e agachamentos, atalhos, interface animada própria e feedback local. Ao minimizar/encerrar e regressar, mostrar ronda/bloco corretos; cronómetros em fundo só nos estados que admitem continuidade; confirmar treino e voltar a abrir sem o duplicar. Sem impor permissões da câmara para corda ou treino manual.
4. **P1 · Evolução e biblioteca** — Impacto alto; esforço médio/alto; risco de dados médio. Introduzir pranchas, passadas, ponte de glúteos, variantes de flexões e puxadas com barra apenas quando houver equipamento. Acrescentar variantes fáceis, notas por bloco e progressão contra o último resultado da mesma variante. Gráficos separados: força por exercício, tempo ativo de corda, saltos declarados e rondas híbridas; nunca somar saltos aos recordes de flexões nem reaplicar XP. Validar histórico e migração com conjuntos reais anonimizados só se autorizados; CI apenas com sintéticos.
5. **P2 · Diferenciação validada em aparelhos** — Impacto potencial alto; esforço e risco altos. Primeiro criar guias originais leves, mapa corporal e programas com progressão; depois investigar sensores de movimento ou câmara para contar saltos. Comparar por aparelho e superfície com referência manual; medir erro absoluto, repetições omitidas/duplicadas, cobertura, atraso, bateria e calor. Sem modo automático por defeito sem evidência, e sempre com alternativa manual. Só depois considerar widget, relógio ou serviços de saúde.

## Contrato de armazenamento e entrega

O formato atual é especializado em flexões e usa preferências locais; não trocar todo o armazenamento para lançar o novo ecrã. Definir contrato versionado e validar migração/reversão antes de escolher ativação de SQLite; usar bloqueio de gravação idempotente e evitar duas fontes de verdade. Adiar uma exportação única dos novos tipos até existir versão que os represente sem perda. A API da câmara existente não deve ser pressuposta adequada a outros movimentos.

Cada fase tem revisão de diff, testes, acessibilidade e regressão do caminho antigo. Antes de dizer «pronto»: testes automatizados com casos de relógio e retoma, percurso no emulador e em ARM64 físico, modo avião, foco, interrupções e ecrã bloqueado. Preparar APK de teste apenas após critérios aplicáveis, sem alterar identidade de distribuição nem publicar sem autorização.
