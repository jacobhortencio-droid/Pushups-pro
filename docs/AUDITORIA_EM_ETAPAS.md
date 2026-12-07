# Flexões Pro — registo de implementação e de validação

Base de trabalho: 1.11.0+15, branch de estabilização, commit
`f5e8081b8f205f2d3a20773e4a866f9b9dffb571`. A branch de iteração
`jacob/flexoes-pro-plano-integral` só executa verificações sem APK.
O APK da 1.11 não é substituído durante esta etapa.

A fonte dos requisitos A01–F10 é [o plano original](FLEXOES_PRO_PLANO_2026-12.md).
O estado de um item só passa a validado quando a saída correspondente estiver
demonstrada. Implementado em código não significa verificado num aparelho.

## Linha de qualidade

| Trabalho | Critério de saída antes do APK |
| --- | --- |
| Dados e motor | Repetir conclusão após falha sem duplicar; preservar data e origem; testar exclusões e rascunho; importar JSON antigo/CSV sem tocar dados não selecionados. |
| Plano e rotinas | Concluir sessão planeada pelo treino real; reiniciar sem perder inscrição; respeitar pausas e arquivo sem destruir rotinas. |
| Interface e movimento | Primeira ação evidente; repetições legíveis; movimento aumenta com ação real, não em loop; reduzir movimento, texto 200%, 320 dp, foco e semântica; sessão manual sem câmara. |
| Câmara | Sem imagem gravada; sinais claros para lente, iluminação estimada e perda de análise; fallback manual; medir preview e análise separadamente antes de alegar ganho de precisão. |
| Privacidade e distribuição | Testes de fonte, análise, regressões e dependências; nenhum APK intermediário. Depois da autorização aplicável e dos critérios, inspecionar APK e validar Android separado de release estável. |

## Evidência de fase: privacidade e histórico

- Três testes de política Android executados na fonte; os recursos XML foram
  processados por AAPT2, sem gerar APK. Backup do fabricante não verificado.
- Índice de histórico, ordenação estável, calendário e paginação visual testados
  com 10 mil registos sintéticos. É um teste funcional, não um benchmark de
  consumo físico nem substitui migração SQLite.
- Testes de interface confirmaram sinais de dia com treino, navegação entre
  meses e ausência de overflow em 320 dp / 200% no fluxo exercitado.
- As animações do contador são ativadas por contagem crescente; voltar,
  corrigir ou carregar um valor existente não simula uma repetição. Com
  movimento reduzido o contador muda imediatamente, sem animação.

## Limites e próximos gates

Teste físico obrigatório antes de classificar o pacote como pronto para
produção: duas versões com dados reais, atualização com identidade e
certificado compatíveis, envio e importação reais de ficheiro, TalkBack e
sessões com luz/roupa/lentes variadas em três classes de Android. Não se
infere precisão global a partir de um vídeo sintético ou do primeiro frame.

Os itens de conta/sincronização cloud, Wear OS, replay de vídeo, assinaturas e
publicação dependem do objetivo de produto, material/dispositivos e/ou
aprovação explícita prevista no plano. Não os habilitar por omissão.

## Evidência de fase: planos no Hoje, preferências e rotinas portáteis

- Hoje distingue sessão disponível, recuperação e conclusão; o atalho abre o plano sem iniciar a câmara.
- Estatísticas filtram a origem registada e Fundação Técnica. Histórico legado aparece como origem desconhecida; CSV exporta todo o histórico, não os resultados filtrados.
- A cópia de preferências/rotinas tem formato separado da cópia de treinamentos. Preserva as versões de histórico legadas, apresenta conflitos, não marca nada automaticamente e bloqueia uma prévia desatualizada de alterações.
- Alterar preferências e adicionar rotinas selecionadas usa uma escrita lógica conjunta. Não é migração de base de dados, transferência por dispositivo ou garantia de downgrade: continuar a guardar a origem até validar a importação em hardware.
- Não inclui XP, plano ativo, rascunho, credenciais nem permissões. Regras, tempo e validação do APK não foram contornados.

Após corrigir a interação de confirmação de exclusão no teste do ecrã integrado, a suíte completa local passou: 130 testes Flutter. A análise não apresentou erros ou avisos (41 informações). Nenhum APK gerado.

## Evidência de fase: recuperação de preferências danificadas

Se a cópia ativa v2 de preferências estiver danificada, o arranque não altera dados. Uma ação explícita oferece recuperar definições e rotinas anteriores, ou predefinidas, e guarda primeiro o original localmente. Não promete reconstruir alterações recentes. Não toca em treinos, XP nem rascunhos. Não recupera uma versão futura, uma cópia entretanto alterada ou sobrescreve um original de recuperação distinto. O fluxo não substitui migração SQLite nem testes em aparelhos.

## Evidência de fase: base SQLite em sombra

- A origem continua a ser a base atual. A etapa valida o snapshot original
  sem o regravar, retém sessões legadas com IDs repetidos e separa os
  rascunhos ativos dos obsoletos ou já gravados.
- A cópia de desenvolvimento só pode ser solicitada explicitamente. No
  Android, o canal só é registado se a app estiver marcada como depurável
  e o ficheiro fica fora das cópias automáticas do sistema.
- O marcador e todos os valores entram na mesma transação. Uma nova
  ligação de leitura confere conteúdo antes do recibo. A repetição com a
  mesma impressão digital confere a cópia sem reescrever; uma origem
  diferente nunca substitui uma cópia anterior.
- Uma mudança na origem invalida o recibo. A releitura não constitui
  exclusão mútua com a app durante um futuro corte; ainda não existe
  promoção, leitura de treinos a partir da sombra ou migração automática.
- Próximo passo: testar com a ligação SQLite real num aparelho, quedas e
  concorrência; conceber recuperação e exclusão mútua antes de ligar
  qualquer migração ao arranque. Nenhum APK/AAB foi gerado nesta fase.


## Evidência de fase: concorrência e recuperação da cópia em sombra

- A escrita do histórico e do rascunho, a remoção das cópias legadas e
  a recolha das chaves ficam ordenadas numa fila por isolate Dart.
  O I/O da sombra fica fora da fila, para não travar a gravação de treinos.
- A releitura final aguarda escritas já em curso e rejeita uma origem
  alterada; uma falha de escrita não bloqueia a fila nem passa os bytes
  rejeitados à sombra. O armazenamento ativo e o arranque não mudaram.
- O harness com SQLite/JDBC encerra um processo sem limpeza antes e
  depois do commit, e verifica rollback ou reutilização em novo processo.
  Falta repetir no ciclo Android real, com Flutter e o plugin instalado.
- A fila não é uma barreira entre processos ou ao longo de uma futura
  promoção. Não foi ativado o SQLite nem gerado um APK/AAB.

### Históricos antigos com IDs repetidos

- Ao confirmar uma cópia JSON para um histórico vazio, a app preserva
  todas as linhas validadas, incluindo sessões cujo identificador coincide.
  Reabrir a mesma cópia reconhece todos os treinos sem os adicionar de novo.
- Num histórico com dados, a importação continua a preservar o destinatário:
  uma sessão sem equivalente com um ID já presente é sinalizada como conflito.
  CSV antigo mantém a sua política de deduplicação.
- Progresso confirma o treino selecionado e remove apenas essa linha, mesmo
  havendo outra com o mesmo ID. Se o histórico mudar desde a seleção e a linha
  já não puder ser identificada, pede nova seleção em vez de apagar por ID.
- O cenário sintético de 8 e 12 repetições cobre prévia, cancelamento,
  restauro, repetição, eliminação individual e reabertura da interface.
  Não usa dados de clientes. Ainda não é migração para SQLite nem validação
  do seletor em aparelho físico. Não foi gerado APK.

### Contagem por câmara com várias séries

- A contagem principal mostra as repetições aceites pelo treino, a série
  atual e a meta, incluindo quando se começa por toque ou se retoma um
  rascunho. Laboratório de enquadramento e confiança não contam como treino.
- Entre séries, a mesma rota mostra o descanso. O fluxo para a análise,
  liberta a câmara e não a reabre ao terminar o descanso ou ao regressar
  à app. O utilizador inicia a série seguinte explicitamente ou volta
  ao treino manual. Respostas atrasadas do segmento anterior são ignoradas.
- Os testes simulam uma repetição manual, mudança para câmara, pausa, volta
  do segundo plano, reabertura voluntária e conclusão com os totais exatos.
  Isto não mede precisão do detector, resolução real, calor ou estabilidade
  do Android físico. Nenhum APK foi gerado nesta fase.

### Histórico portátil e marcações do Natal

- A cópia JSON de histórico só transfere treinos. Mesmo quando a sessão
  inclui o identificador do Desafio de Natal, não leva as marcações, a
  inscrição na Fundação Técnica, nem o XP. A prévia explica o limite
  e não recalcula estas informações a partir das repetições importadas.
- Um cenário sintético distingue conclusão com treino, marcação manual,
  desmarcação explícita de uma sessão com treino e treino parcial.
  A transferência deixa intocadas as marcações do aparelho de destino.
  A captura de migração e o protótipo SQLite conservam os dados originais.
- A futura migração ativa terá de manter exatamente estas diferenças
  após reabrir e permitir reversão. Qualquer transferência de marcações
  entre instalações deve ser uma opção explícita, com versão e conflitos
  próprios. A chave legada tem dia e horário, mas não ano; não a reutilizar
  entre edições sem um identificador de edição. Não foi gerado APK.

### Saída manual da câmara com texto ampliado

- A 640 × 320 dp com texto a 200%, a abertura lenta da câmara provocava
  um overflow de 140 px no teste de interface antes da correção.
- Estado da câmara e instruções passam a ser roláveis; a ação de voltar
  ao modo manual não fica dentro dessa rolagem. A saída mantém alvo de
  pelo menos 48 dp e respeita as margens do sistema. O progresso da
  série tem uma descrição semântica explícita, sem anúncios a cada frame.
- O teste usa câmara simulada, margens de sistema simuladas e a rota
  real da câmara para verificar abertura lenta, laboratório e saída,
  incluindo libertar a câmara e remover o pedido de ecrã ativo.
- Falta validar TalkBack, orientação, recortes e a imagem em aparelhos
  físicos. Não mudou o detector nem foi gerado APK/AAB.

### Paginação do histórico em SQLite, apenas em laboratório

- O protótipo cria um índice de resumos sobre uma cópia já validada; o dia
  local e a posição original preservam a ordem da app e todos os treinos
  com IDs antigos repetidos. A prévia não usa a cópia v1 por baixo de uma
  v2 presente, nem recalcula XP, marcações ou rascunhos.
- A suíte SQLite em ficheiro percorre 10 000 linhas fictícias sem perdas ou
  duplicações de paginação e verifica que a consulta usa o índice. Interrompe
  um processo antes e depois de confirmar a transação e verifica a nova
  ligação. Alterações nos bytes ou linhas não recebem um recibo de sucesso.
- A fixture de Natal e rascunho aposentado usada em Flutter e SQLite conserva
  as marcações verdadeiras, falsas e ausentes, tal como os bytes do rascunho.
  Nenhum treino é criado a partir dele.
- Próximo passo: ligar a comparação de leitura paginada ao caminho Android
  de desenvolvimento e confirmar armazenamento, concorrência e recuperação
  em aparelho. O armazenamento ativo e o arranque não mudaram; sem APK/AAB.

### Verificação de páginas pelo código nativo de desenvolvimento

- Flutter entrega ao canal debug os resumos ordenados como em Progresso.
  O Java materializa o índice separado e confere os valores e a ordem
  em páginas, incluindo entradas repetidas, fim do histórico e nova abertura.
  O canal devolve contagens, não conteúdo de treinos; um recibo da origem
  alterada é inválido. Não há chamada automática na app.
- O ensaio nativo no computador percorre 250 páginas para 10 000 treinos
  fictícios, provoca interrupção de escrita e recusa alteração numa linha
  com a mesma contagem. O teste Flutter do transporte conserva a marcação de
  Natal e o rascunho byte por byte.
- Isto é compilação das classes Java contra o SDK e execução com SQLite/JDBC,
  com o canal simulado no teste Flutter. Não é validação num Android físico.
  Não houve troca de armazenamento, novos acessos nem APK/AAB.

### Nova tentativa após interrupção e treino entretanto guardado

- Uma origem mais recente já não colide com o ficheiro de uma origem anterior.
  A verificação debug reserva a cópia pelo identificador dos bytes; preserva a
  sombra anterior e conserva o limite de três novas cópias. No limite, uma
  origem nova é recusada sem apagar as anteriores.
- O ensaio local do código Java termina processos após a reserva e após a
  gravação da base, antes do índice, e confirma que a mesma ou outra origem
  pode ser retomada. Um teste de interface Flutter guarda um treino pelo
  fluxo normal entre tentativas, confirma que aparece uma única vez e que
  repetir a verificação não atribui XP adicional nem altera Natal ou rascunho.
  O canal desse teste é simulado, e o SQLite do ensaio Java corre no computador.
- A base ativa e o arranque não mudaram. Ainda faltam validação num Android
  físico e um mecanismo explícito de recuperação antes de qualquer promoção.
  Nenhum APK/AAB foi gerado.

### Pré-visualização e resolução de análise separadas

- A configuração da pré-visualização não muda. No Camera2 Android, imagens
  NV21 suficientemente grandes podem ser compactadas ainda no código nativo,
  antes do Flutter; preservam todo o enquadramento e os metadados de rotação.
  O laboratório distingue as dimensões da pré-visualização e da análise.
- No cenário 1280 × 720 → 640 × 360, cada fotograma NV21 transporta
  345 600 bytes em vez de 1 382 400. Testes sintéticos conferem planos
  separados e intercalados, padding, ordem VU, limites e entrada truncada.
- Este passo não muda o tamanho do stream do sensor, não mede fluidez,
  aquecimento ou precisão em pessoas e não ativa CameraX. As verificações
  incluem funções Java em computador e câmara/canal ML simulados em Flutter.
  Ainda falta validação em Android físico e a opção de análise em detalhe.
  Sem APK/AAB intercalar.

### Retoma automática e confirmação de série

- Este passo substitui a regra anterior de reinício sempre manual entre
  séries em modo Câmara. Numa sessão iniciada pelo utilizador, a câmara é
  libertada durante a pausa e abre uma vez no fim, se a rota continua visível
  e a app ficou em primeiro plano. O ecrã de pausa permite desligar a retoma
  para essa sessão ou voltar ao modo manual. Ir ao fundo, bloquear o ecrã
  ou fechar a rota impede a reabertura automática nessa pausa.
- A pausa mostra a série que terminou e o total aceite. O ensaio de duas
  séries de 10 prova que a pausa começa na décima repetição, que a câmara
  não inicia antes dos 60 s, e que resultados do segmento anterior não entram
  na segunda série. O último grupo fecha uma única sessão, com [10, 10] e
  20 flexões, sem terceira abertura. A combinação real de ecrãs foi
  exercitada com plugin e resultados de pose simulados.
- O menu Android da câmara distingue resolução de pré-visualização e análise.
  “Análise em detalhe” conserva a imagem integral e continua por defeito.
  “Análise mais leve” seleciona explicitamente NV21 para usar a redução
  previamente validada a nível de conversor. Se a abertura leve for recusada,
  tenta detalhe antes de baixar a resolução do ecrã. Não mudou o formato
  padrão nem se promete deteção de uma pessoa distante.
- Não houve teste num Android físico, nem APK/AAB intercalar.

### Enquadramento e distância aparente no laboratório

- O laboratório distingue ausência de pose, pontos pouco claros, braço
  ou anca junto à margem, tronco pequeno no fotograma e pose inclinada.
  Sugere uma correção específica ou indica enquadramento lateral adequado.
  A análise usa os limites orientados da imagem do detetor, não a
  resolução da pré-visualização. Não calcula distância física.
- A indicação requer três fotogramas analisados consecutivos com a mesma
  avaliação. Trocar de lente, orientação ou tamanho do fotograma, sair do
  laboratório ou perder o fluxo limpa a indicação anterior. O histórico
  não recebe imagens, pontos ou repetições do laboratório, e as regras
  que contam as flexões não foram alteradas.
- Testes sintéticos exercitam uma só lateral visível, rotação, imagem
  espelhada, confiança insuficiente e alternância de indicações. O teste
  integrado usa câmara e detetor simulados, não uma pessoa ou um telemóvel
  real. Os limiares de tamanho e margem são preventivos e carecem de
  validação em diferentes lentes/distâncias. Não foi gerado APK/AAB.

### Explicações de flexões não contadas

- Durante a contagem, uma descida seguida de regresso ao topo sem observar
  a posição baixa tem uma indicação própria. Se a câmara perdeu o braço ou
  o tronco nesse movimento, a app indica enquadramento em vez de atribuir
  o problema à amplitude. Uma sequência curta ou demasiado próxima da
  anterior também recebe uma indicação específica.
- O aviso de um movimento fica visível por até dois segundos, ou até
  começar outro movimento/contar uma flexão. Não grava imagens, não
  atribui nota de técnica e não altera os limiares de contagem ou séries.
- Os testes distinguem perda breve (continua a aceitar os movimentos que
  já eram válidos), perda prolongada, retorno sem descida completa,
  sequência instantânea e intervalo curto. A interface foi testada com
  pose e câmara simuladas. Não foi gerado APK nem testado num telemóvel.

### Sinal de arranque após a pausa e guia visual de ritmo

- O relógio continua a iniciar a reabertura aos 60 segundos, quando
  configurado. No treino com câmara, o aviso sonoro/tátil de início já não
  dispara enquanto a lente está a abrir. Só é emitido, uma vez, quando a
  nova série tem uma posição superior observada com confiança. Respeita
  as opções de áudio e vibração; a pausa em treino manual mantém o aviso.
- “Guia visual de ritmo”, disponível no menu da câmara, é opcional. Aguarda
  a posição inicial, sugere 2 s a descer e 1 s a subir, e para com perda de
  seguimento, ausência de análises, pausa ou mudança de câmara. O guia
  não adiciona repetições nem determina se um movimento conta.
- O teste integrado deixa a segunda câmara pendente depois dos 60 s,
  confirma que não há sinal adiantado, simula posição baixa antes da
  inicial, e injeta pontos de pose para uma primeira repetição completa.
  Depois confirma um único sinal e duas séries de 10. Isto não mede o
  tempo de abertura, a orientação sonora/tátil ou a precisão num telefone
  real. Nenhum APK/AAB gerado.

### B09 — guia dos quatro apoios

- O Guia tem fichas expansíveis para parede, apoio elevado, joelhos e
  chão. Cada ficha explica posição inicial, descida e subida. O guia
  interativo clássico e o 3D continuam reservados à flexão no chão.
- A geometria de câmara usa o ângulo do segmento ombro–anca em relação
  à horizontal e um limite de 47° por omissão. Além de rejeitar posturas
  mais verticais, os pontos usados não distinguem joelhos de pés como
  apoio. Não se alteraram os limiares nem se ativou contagem automática
  específica das outras variantes. O modo manual não depende da câmara.
- O teste de interface entra pelo menu real, em 320 dp e texto a 200%;
  abre e fecha as quatro fichas, verifica instruções e indicações de
  contagem, respeita movimento reduzido e volta ao contador manual.
  Não é um teste TalkBack ou físico; nenhuma imagem adicional, permissão,
  dependência, gravação de variante ou mudança ao histórico foi introduzida.
- Próximo: atribuir a variante no início efetivo do treino, preservar
  rascunhos e formatos de exportação antigos e filtrar estatísticas sem
  inventar a variante de um treino histórico.

### B02/B09 — desfazer a última repetição

- Desfazer a única repetição elimina o rascunho e também liberta a
  rotina, o identificador e a atribuição retidos em memória. A próxima
  repetição inicia outra sessão com a seleção e data correntes.
  Desfazer quando ainda sobram repetições não reinicia a sessão.
- O teste pelo ecrã real de treino reproduziu o erro antes da correção:
  depois de desfazer e escolher Base Iniciante, o seletor mantinha Treino
  Livre. A verificação atravessa a meia-noite e exige uma única sessão
  gravada, nova data, nova rotina, uma repetição e XP sem duplicação.
- Isto prepara o registo da variante, mas ainda não grava esse campo.
  Nenhum APK nem validação em dispositivo físico nesta etapa.

### Câmara — aviso quando a retoma automática está desligada

- Se a pessoa desligar a retoma automática e ficar no ecrã da pausa,
  o fim natural do tempo volta a emitir um aviso, conforme as preferências
  de som e vibração. A câmara continua desligada até ao toque explícito.
- Saltar a pausa ou sair do primeiro plano durante a pausa não emite este
  aviso. Com retoma automática, mantém-se o comportamento anterior:
  silêncio no fim da pausa e sinal apenas após detetar a posição inicial.
- O teste reproduziu a omissão do aviso antes da correção. Com câmara e
  sinais simulados, distingue o fim natural aos 60 s, salto e interrupção,
  confirma que a lente não abre e que o sinal de prontidão não sai antes
  da reabertura manual e da chegada da posição inicial. Sem APK nem
  medição de som/vibração num telefone.

### B09 — selecionar e guardar a variante por sessão

- O treino permite escolher parede, apoio elevado, joelhos ou clássica.
  A primeira repetição fixa a escolha. A régua de contagem manual continua
  funcional para todos os apoios; só a clássica oferece a câmara. Um
  rascunho antigo sem variante conserva a forma de retoma anterior.
- A atribuição guarda um identificador opcional, não o nome traduzido.
  A variante sobrevive ao rascunho, histórico e JSON. O calendário e a
  lista de histórico mostram o apoio registado. Dados antigos sem variante
  não são classificados. IDs futuros válidos são mantidos no JSON sem
  apresentar o código bruto na interface.
- Cópias antigas com ou sem metadados podem corresponder à mesma sessão
  sem sobrescrever o valor local. Variantes conhecidas contraditórias ou
  diferenças nos outros metadados continuam a ser conflitos. Não se
  mudou a impressão digital das rotinas, CSV ou versão dos formatos.
- Os testes passam pelo treino, retoma, finalização, histórico,
  calendário, importação repetida e desfazer até zero. A câmara não foi
  calibrada para as novas variantes. Não houve APK ou teste físico.

### B09/D05 — filtrar a evolução por variante

- O filtro de evolução separa os quatro apoios nos indicadores, gráficos,
  histórico e calendário, combinando com origem e Fundação Técnica.
  Treinos antigos e apoios futuros não reconhecidos podem ser vistos
  juntos sem atribuir uma variante falsa. O CSV continua completo.
- O teste usa sessões sintéticas na mesma data, verifica totais separados,
  entrada no calendário e reposição do filtro. A contagem da câmara e os
  formatos de armazenamento não foram alterados nesta etapa.

### B06 — conquista de variantes com evidência no histórico

- “Explorador de variantes” lê os apoios distintos de treinos guardados.
  Repetir a mesma variante, ou ter origem antiga sem variante ou um ID
  ainda não reconhecido, não aumenta a contagem. A meta fala em prática,
  não em domínio técnico medido. Não anuncia um prazo que a app não mede.
- A conclusão exige um toque explícito e é verificada novamente na fila
  de escrita. Importar histórico pode repor a evidência, mas não atribui
  XP ou avança a Fundação automaticamente. Conquistas e XP já obtidos
  ficam intactos. O Desafio de Natal e a Fundação mantêm os seus critérios
  de volume e datas: não lhes foi imposta uma variante retroativamente.

### B06 — sequência de sete dias consecutivos

- O desafio usa a melhor série de dias civis consecutivos com treino
  guardado. Sessões no mesmo dia contam uma vez, datas futuras não
  contam e a ordem de gravação não interessa. A contagem da sequência
  ativa e o XP diário mantêm as regras anteriores.
- Repor um dia em falta com uma cópia pode completar a sequência, mas
  não atribui XP sem um toque explícito. A mesma regra é avaliada ao
  mostrar o cartão e outra vez dentro da gravação serializada, de modo
  que apagar um treino antes de concluir não deixa usar uma ação antiga.
  Conquistas já guardadas permanecem. Não altera Natal nem Fundação.

### B06 — 100 flexões na mesma semana

- A meta é de volume registado, não de qualidade técnica: o melhor
  total de uma semana civil (segunda a domingo) deve atingir 100.
  Usa o dia de treino guardado e ignora datas inválidas ou futuras.
  Sessões distintas no mesmo dia contam para o volume.
- A interface e a atribuição explícita e idempotente de XP usam o
  mesmo cálculo. Não se somam semanas diferentes, não há expiração
  do direito de reclamar uma meta passada, e as conquistas anteriores
  não são revogadas. Não altera o Desafio de Natal nem a Fundação.

### B06 — Pico da Pirâmide

- A meta exige um único treino guardado com 10, 15, 20, 15 e 10
  repetições por série, na ordem indicada. As metas são partilhadas com
  a rotina Pirâmide de Resistência. O total tem de coincidir com as
  séries; treinos diferentes ou séries a mais não são combinados.
- O cartão indica quantas séries iniciais coincidem no melhor treino.
  Datas inválidas/futuras não são elegíveis. É uma validação do registo
  de treino, não da qualidade do movimento. Só atribui XP numa ação
  explícita e única; conquistas antigas são preservadas.

### B06/D07 — Tempo sob tensão

- “Treinar ritmo” abre uma sessão de 3 × 5. Conta até cinco sessões
  completas e guardadas, cada ID apenas uma vez. Verifica a rotina e
  metas originais, as séries efetivas, o total e a data do treino.
  Treinos livres com as mesmas séries, parciais e futuros não contam.
- O modo manual apresenta a sugestão de descida em 3 s. Na câmara,
  o guia visual opcional usa 3 s nesta rotina e mantém 2 s nas outras.
  O relógio do guia não mede o movimento nem altera o detetor.
- Não há alterações a formatos, permissões ou fotografias. Uma cópia JSON
  pode repor sessões elegíveis, mas não o XP. A conquista existente não
  é revogada; para novas conquistas o mesmo cálculo valida a ação na fila
  de escrita e só concede XP uma vez. Ainda falta medir cadência real e
  validar o comportamento em Android físico.

### D04 — recordes e comparação por variante

- Em Evolução, o destaque global passa a mostrar o pico de volume diário,
  não um recorde que mistura apoios. O painel separado calcula a melhor
  série e sessão por variante reconhecida na janela de 7/30/90 dias.
- O volume por variante compara as duas últimas semanas civis completas,
  de segunda a domingo, mesmo quando a janela dos recordes muda. A data
  original é preservada, sem misturar semanas em curso ou futuras.
- Filtros atuais aplicam-se aos recordes e semanas. Sessões sem apoio
  conhecido continuam no volume geral, histórico e CSV. Séries cujo
  total contradiz a sessão não entram no recorde de série. O índice e
  os formatos de armazenamento não mudam.

### A07 — sinal visual de série concluída na pausa manual

- Quando o toque atinge a meta de uma série intermédia, o descanso começa
  imediatamente. A pausa mostra a série concluída, com um traço de 300 ms
  em Flutter nativo (estático com movimento reduzido ou navegação acessível).
- A pausa pedida a meio de uma série, a retoma de um rascunho e o HUD
  da câmara não disparam a animação. Nada foi acrescentado ao registo de
  treino, permissões, dependências ou ao relógio da pausa.
- O teste de widget verifica a mensagem, a duração e o movimento reduzido,
  com pausa explícita sem celebração e avanço normal da série.
  Desempenho e TalkBack em Android físico continuam por validar.

### B09 — enquadramento didático do Guia 3D

- Na demonstração opcional da clássica, a vista inicial é lateral
  (90°/82°). O botão diagonal (55°/65°) ajuda a ver a distância
  entre as mãos. O arrasto e a pausa continuam disponíveis. Voltar
  à posição inicial pára o clip em vez de o reproduzir novamente.
  Sair do primeiro plano pausa, sem reprodução automática no regresso.
- O ficheiro GLB local é o mesmo. Em Blender, a projeção de cinco
  poses da animação mostra a extensão cabeça–pé de lado e a
  separação dos pulsos na diagonal. Não equivale a verificar o
  enquadramento real no WebView Android.
- Testes Flutter simulam o controlador, verificam as chamadas, o
  carregamento, o fallback quando um comando falha, o fecho e o
  ecrã estreito com fonte a 200%. O guia 2D continua independente e
  respeita reduzir movimento/navegação acessível. Outros apoios
  continuam com instruções 2D; os respectivos modelos 3D não foram
  incluídos nesta fase.

### B09 — demonstração 3D com apoio elevado

- Guia → Demonstrações 3D permite escolher Clássica ou Apoio elevado.
  A troca fecha a vista anterior e não inicia outra sem toque. O apoio
  elevado continua com contagem manual: o novo modelo é didático e não
  altera, nem treina, o detetor da câmara.
- O GLB original de 297 432 bytes, criado para o Flexões Pro sem fontes
  externas, tem um único clip de 2,5 s. As palmas apoiam-se numa superfície
  firme e os pés ficam fixos. Os braços são articulados a partir de cada
  apoio, em vez de rodar a animação clássica. As proporções são ilustrativas.
- O teste do GLB analisa 61 amostras por braço depois da exportação,
  verifica o contacto, a descida/subida, o clip único, o orçamento de
  tamanho e a ausência de referências externas. Os testes Flutter
  verificam a troca, a invalidação de callbacks antigos, os controlos a
  320 dp/200% de fonte e a conservação da alternativa textual.
- Fonte: `experiments/guide_3d/build_incline.py`, Blender 4.3.2. Para
  validar sem Blender, executar `python3 scripts/test_guide_assets.py -v`.
  O WebView Android real e o desempenho em telemóvel não foram validados
  nesta fase.

### B09 — atleta estilizado no guia de apoio elevado

- O atleta passa a ter rosto, cabelo curto, roupa de treino e mãos
  modeladas. A cena continua a ser uma ilustração, não a representar
  um atleta real nem a medir postura. A clássica conserva o GLB anterior.
- Foram reutilizadas geometrias entre peças com o mesmo material.
  O novo GLB tem 255 040 bytes (antes: 297 432), sem texturas externas.
  O teste mantém as 61 amostras de contacto dos pulsos, o clip único
  e verifica que os detalhes continuam presentes no ficheiro exportado.
- A instrução acompanha a animação: mãos no apoio, pés no chão e
  ombros/anca a descer em conjunto. A imagem de revisão foi renderizada
  no Blender; a reprodução e a libertação do visualizador no WebView
  Android continuam a exigir teste instalado.

### B09 — demonstração na parede e ciclo de vida do 3D

- A variante «Na parede» tem um clip distinto de 2,5 s e reutiliza o
  atleta original. Os controlos laterais e diagonais não iniciam a
  animação. As mãos encostam à parede e os pés permanecem no chão.
  Isto não altera a deteção pela câmara, reservada à clássica.
- Substituído o widget de terceiros por uma integração WebView sob
  controlo da app. Foi removido o servidor HTTP loopback do guia e a
  correspondente exceção Android; conserva-se o mesmo motor JS fixado.
  A WebView serve apenas cinco recursos do pacote numa origem sintética.
  Fechar ou trocar a variante invalida as callbacks e a ligação de
  comandos. Erros do motor mantêm o guia de texto disponível.
- Testes Flutter: rotas permitidas, resposta a recursos ausentes, troca
  de variantes a 320 dp/200%, fallback e callbacks antigos. Testes GLB:
  contacto em 61 amostras, clip único, movimento, orçamento e recursos
  incorporados. Verificação do motor WebView em Android físico, arranque
  em modo avião e desempenho no aparelho ainda pendentes. Não foi
  produzido APK intercalar.

### B09 — demonstração com apoio nos joelhos

- A quarta variante usa um clip próprio de 2,5 s, com os joelhos no
  tapete e as palmas no chão. O boneco é ilustrativo; a câmara
  continua a não contar automaticamente as três variantes.
- O mesmo gerador constrói os modelos estilizados do apoio elevado,
  da parede e dos joelhos (`--knees`, Blender 4.3.2). A clássica conserva
  o seu modelo original.
- Validação: continuidade do contacto dos pulsos em 61 amostras,
  joelhos estacionários durante a descida, clip autocontido e interface
  com as quatro escolhas a 320 dp/200% de fonte. O render Blender
  destina-se à revisão visual; falta verificar a WebView Android
  instalada, TalkBack e fluidez num aparelho real. Sem APK intercalar.

### B06 — temporada pessoal mensal

- Em Planos → Desafios pessoais, o primeiro objetivo renovável conta
  seis dias civis com flexões guardadas no mês atual. Treinos manuais,
  por câmara ou parciais contam se tiverem flexões guardadas; vários
  treinos no mesmo dia continuam a valer um único dia.
- A leitura exclui datas futuras, inválidas e registos sem repetições.
  O primeiro dia do mês muda o período mostrado sem apagar histórico,
  alterar XP, marcar o Natal ou introduzir rede/esquema de dados.
- Testes cobrem duplicados por dia, transição de ano e a apresentação a
  320 dp com texto a 200%. A leitura assistida em TalkBack continua
  pendente em aparelho. Sem APK intercalar.

### D07 — piloto de estimativa do tempo de uma flexão

- Opção desligada por defeito em Contagem inteligente → Qualidade da
  câmara → Estimar cadência pela câmara. O guia visual de ritmo continua
  separado: sugere um tempo, não substitui uma observação.
- A estimativa é a duração aproximada de uma repetição já reconhecida,
  do último fotograma válido em cima ao regresso, com pelo menos duas
  amostras da descida, duas da subida e uma no fundo. Usa relógio
  monotónico na receção para análise, não FPS nominal, tempo de
  processamento nem duração da sessão. O resultado inclui o número de
  fotogramas usados e não é uma medição biomecânica.
- Rejeita perda de seguimento, confiança abaixo de 0,70, troca de braço,
  falha de alinhamento, repetição acima de 12 s, timestamps não
  crescentes e intervalos acima de 250 ms entre amostras. Uma repetição
  sem estimativa continua a contar pelas regras anteriores e substitui
  a indicação da estimativa anterior. Pausa/rotação/reinício limpam a
  janela de amostragem. Limites iniciais conservadores, não calibrados
  em aparelhos.
- Só guarda em memória o resultado da última repetição nesta câmara;
  não cria histórico, exportação, imagens, landmarks ou tráfego novo.
  Testes sintéticos verificam rejeição e preservação da contagem;
  faltam comparação com referência em Android físico, amplitude e
  desenho do diário/exportação privada. Sem APK intercalar.

### F04 — Evolução com históricos extensos

- A ordenação civil estável acontece quando se carrega ou altera o
  histórico, não a cada filtro. A seleção ativa tem totais por dia
  próprios. Guardam-se apenas o índice completo e o da seleção atual;
  não acumula índices de combinações anteriores.
- Os recordes consultam as datas inclusivas por pesquisa binária e
  reutilizam o cálculo até mudar o dia, o período ou o índice.
  Reaplicar um filtro idêntico não reduz a paginação já aberta.
- Testes com 10 mil registos sintéticos verificam ordem, janelas,
  paginação e totais. Na interface, uma sessão acrescentada atualiza
  os recordes sem perder o filtro. O ensaio comparativo
  `dart experiments/history/benchmark_filters.dart` mede somente
  a escolha de filtros no ambiente de execução, não os frames ou a
  memória num telemóvel. Sem alterações a armazenamento, exportação
  ou migração SQLite.

### F06 — prévia e cópia do diagnóstico da câmara

- «Ver diagnóstico» existe no Laboratório de câmara e no ecrã de
  arranque/falha. A prévia é um retrato do momento da abertura, não
  um registo persistente. «Copiar relatório» é uma ação separada.
  Fechar ou cancelar não toca na área de transferência.
- Lista controlada: estado, lente por tipo, orientação, resoluções
  disponíveis, perfis, formato recebido e contadores do último
  intervalo. Não inclui nomes internos, erros do plugin, imagens,
  dados de treino, pontos anatómicos ou identidade do aparelho.
  Um intervalo sem amostra é distinguido de contadores a zero.
- Falha de cópia tem mensagem própria. Não há envio, escrita de
  ficheiro, rede nova, armazenamento da prévia nem alteração no
  contador. O modo manual permanece acessível.
- Testes Flutter exercitam uma câmara simulada, recusa de permissão,
  cancelamento, cópia explícita e erro, incluindo ecrã estreito e
  texto a 200%. Falta verificar comportamento Android e TalkBack.

### E07 — procedência e controlo dos pacotes Android vendorizados

- Comparados os cinco pacotes do repositório com os arquivos exatos do
  Pub, cujo SHA-256 foi conferido com o metadado oficial. 436 ficheiros
  rastreados ao todo; sem omissões de origem, licenças intactas e nove
  alterações locais entre atualizações a ficheiros e um ficheiro novo.
- O inventário registra a diferença por pacote. A análise local e o CI
  de qualidade, sem APK, rejeitam mudança de conteúdo, caminho ou versão
  sem revisão. A comparação opcional com arquivos rejeita conteúdo ou
  licença diferentes do declarado.
- Não alterou bibliotecas nem compilação de produção. Permanecem
  pendentes a auditoria das dependências transitivas Gradle, o inventário
  do artefacto instalado e a validação Android.

### B08 — feedback de voz portuguesa instalado

- Em Definições → Feedback Sonoro, «Voz em português» é opt-in e
  «Ouvir amostra de voz» testa a configuração. As rotinas enviam
  apenas o número da repetição e tipos fixos de aviso. Preferência
  regional do dispositivo, com alternativas AO, PT e BR se instaladas.
- O Android rejeita vozes que o motor marca como online, não instaladas
  ou de outra língua. A app não pede instalação nem troca para voz
  online. Se não conseguir iniciar a voz, mantém o som do sistema.
  Treinar não espera pela inicialização; só a amostra pode esperar
  por ela. Não enfileira uma sequência de avisos antigos e interrompe
  a voz quando a atividade sai de primeiro plano.
- O antigo valor `voice` continua a significar som do sistema. A
  opção nova é guardada nas definições locais mas não ativa voz
  noutro aparelho através da cópia portátil v2. A consulta do motor
  Android é restrita à intenção TTS; nenhuma permissão de microfone
  ou nova permissão de rede é adicionada.
- Testado Flutter (incluindo 320 dp/200%), seleção Kotlin em host e
  compilação isolada da ponte contra Android API 35. Som real, qualidade,
  estado de instalação reportado pelo motor e TalkBack ainda precisam
  de teste em dispositivo. Não foi gerado APK.

### D08 — cartão privado de evolução

- Em Evolução, o cartão usa o período e os filtros atuais, mas não
  escreve os detalhes dos filtros, nomes, datas exatas, histórico,
  identificadores ou dados da câmara. Nenhum indicador vem marcado:
  a pessoa escolhe flexões, treinos, dias ativos e/ou melhor dia.
- A prévia e o PNG usam o mesmo desenho 4:5, 1080 × 1350. Sem métricas
  selecionadas não há exportação. A imagem é criada localmente e
  escrita apenas para o documento que a pessoa escolher no Android;
  sem upload automático. O destino pode ser um fornecedor de ficheiros
  que sincroniza por conta própria. Cancelar não indica sucesso.
- A ponte nativa valida limite de 2 MiB, assinatura e cabeçalho com as
  dimensões esperadas antes de abrir o seletor. Não descodifica imagens
  externas nem pede acesso generalizado ao armazenamento.
- Verificados PNG sem metadados pessoais, seleção e cópia do conjunto
  certo, rejeições de cabeçalho e interface estreita com fonte a 200%.
  Permanece o teste do seletor/ficheiro num Android instalado.

### B08 — cancelar avisos de voz quando se muda de modo

- Ao sair da voz em Ajustes ou por substituição de preferências, a
  app descarta o pedido de amostra na fila e a emissão em curso. Uma
  resposta tardia do motor não ativa o som de reserva depois de mudar
  o modo.
- Regressão automatizada: abrir amostra, mudar para Silencioso e só
  então libertar a resposta anterior. Falta confirmar com motor real
  a interromper um aviso já a tocar.

## Evidência de fase: primeiro treino (A01)

- Hoje oferece escolha de modo quando não existem treinos guardados nem
  rascunho ativo ou por resolver. O toque leva ao contador, não altera
  preferências e só regista uma repetição por ação no contador.
- A opção de câmara entra no enquadramento, sem passar resultados ao treino.
  A ação «Começar a contar» descarta a análise iniciada nessa prévia e passa
  à contagem sem reabrir a lente. Recusar permissão ou sair da câmara deixa
  o contador manual disponível e preserva as repetições já aceites.
- Os testes automatizados incluem 320 × 640 dp e texto a 200%, retoma após
  reconstrução, prévia com uma sequência de poses sintéticas, transição
  para contagem real do motor e alternativa manual. Continua por medir
  o tempo de 30–60 s e por verificar a lente e a permissão em Android real.


## Evidência de fase: retoma em Hoje (A02)

- A ligação a Hoje transmite só um estado (sem métricas ou detalhes do
  treino). Não relê o armazenamento nem abre a câmara. Novo treino só
  abre a escolha de modo quando não existe nada por retomar.
- O atalho retoma a sessão pelo mesmo caminho de recuperação já existente.
  Uma finalização pendente, um formato inválido ou uma falha de leitura
  abre a verificação sem tentar gravar nem descartar dados.


## Evidência de fase: semântica do contador e entrada de câmara (A05/A01)

- O contador expõe o nome, o número atual, a instrução e uma ação de
  ativação, sem ler novamente o número decorativo ou a barra da série.
  Durante a pausa, a ação do contador fica fora da árvore acessível.
- A autoauditoria encontrou no painel técnico o atalho antigo «Voltar
  à contagem». Na primeira utilização foi removido; o caminho explícito
  só é ativado ao receber imagem, sem exigir que o modelo aceite a pose.
  O laboratório de um treino já aberto mantém a sua saída normal.
- As verificações de semântica Flutter não substituem TalkBack real.


## Evidência de fase: aceitação de repetições isolada (F03)

- O controlador de entrada define só se a repetição chega ao treino.
  Preserva os 300 ms na troca de origem, o intervalo de toque configurado
  e a decisão do detetor quando a origem continua a ser a câmara.
- Testes cobrem a fronteira 299/300 ms nos dois sentidos, a independência
  do intervalo manual, rejeições que não avançam o relógio de admissão e
  a reposição do controlador após limpar a sessão.
- Não é uma alteração do detetor nem uma medição de precisão em Android.


## Evidência de fase: interrupção no limite entre pausa e treino

- Antes da correção, alternar para segundo plano e regressar depois de
  acabar a pausa abria uma terceira instância da câmara, mesmo antes de
  reconhecer a posição inicial da segunda série. Reproduzido com o
  controlador simulado já inicializado e com a inicialização pendente.
- Agora, perder o foco nesse intervalo invalida a tentativa automática
  e exige confirmação para iniciar a segunda série. Retomar conserva
  a primeira série. Nenhum fotograma é gravado por este fluxo.
- A reconstrução da interface antes de guardar o histórico e depois
  de o guardar, mas antes de limpar o rascunho, preserva a sessão e
  contabiliza XP uma única vez após confirmação. Fluidez da lente e
  durabilidade após terminar o processo Android ainda exigem aparelho.


## Evidência de fase: temporizador suspenso em segundo plano

- O primeiro plano recalcula o descanso pelo mesmo prazo monotónico que
  o temporizador usa. Uma pausa expirada não bloqueia a série seguinte
  até chegar outro toque do temporizador.
- Se o prazo passar enquanto a app não está ativa, não há sinal sonoro
  ou vibração em atraso. O fim de uma pausa em primeiro plano ainda
  avisa uma vez; a retoma da câmara segue as regras da etapa anterior.
- Testes avançam o relógio com e sem o temporizador em segundo plano,
  conservam o ID e a série anterior e voltam a contar por toque.


## Evidência de fase: armazenamento SQLite cheio

- O erro de espaço do SQLite podia ser ocultado por uma falha ao terminar
  uma transação que o SQLite já tinha revertido. A ponte mantém a causa
  original e devolve um código de diagnóstico sem dados privados.
- Dois ensaios SQLite/JDBC impõem uma quota real ao ficheiro temporário:
  o primeiro preserva a cópia anterior durante falha na escrita; o
  segundo preserva os originais quando a criação do índice falha. Ao
  remover a quota, ambos concluem sem aceitar escrita parcial.
- O teste Flutter conserva os bytes do histórico e do rascunho pendente,
  marcações e XP perante falha e repetição. O canal é simulado nesse teste
  e o armazenamento ativo não mudou. Continua pendente o ensaio de falta
  de espaço e de encerramento do processo num Android de teste.


## Evidência de fase: limite da origem antes da conversão

- O teto de 32 MiB agora é aplicado ao total das chaves, em bytes UTF-8,
  antes de alocar os buffers de exportação ou decodificar JSON. O Dart
  não duplica o buffer criado pelo codificador; o Android continua a
  verificar os limites por si. A leitura das preferências ainda carrega
  os valores originais.
- Os testes validam o limite exato, acentos, emoji, Unicode malformado e
  uma origem acima do teto real, que não chama a ponte nem muda a origem.


## Evidência de fase: atualização Android fora da loja

- A consulta opt-in só corre por toque e exige o ID e o certificado da
  instalação esperada. O contrato fixa o repositório, a tag e o nome do
  ficheiro; códigos iguais ou antigos não são propostos.
- A verificação de dois APKs com as ferramentas do Android recusou as
  duas betas existentes (IDs separados e assinatura de teste). Não se
  inferiu qual delas está instalada no aparelho.
- A transferência em código recusa destinos externos e ficheiros
  truncados, maiores ou com SHA-256 diferente. Testes de streaming usam
  ficheiros sintéticos; verificam limpeza do parcial e preservação de
  ficheiros alheios. Isto verifica integridade, não assinatura do APK.
- Não há canal publicado. Falta a ligação ao instalador, verificação da
  assinatura no aparelho e ensaio com dois APKs consecutivos. Não foi
  gerado APK intercalar.
