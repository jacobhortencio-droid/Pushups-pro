# Validação física Android antes da entrega

**Estado: por executar.** Este é o procedimento para o próximo APK
que passar os testes de código. Teste Dart, análise estática e render
Blender não substituem o APK instalado, a câmara ou o TalkBack reais.

Registar SHA, variante/assinatura (sem chaves), API Android, versão do
WebView, modelo/arquitetura do aparelho e se o resultado veio de teste
físico, emulador ou inspeção. Usar dados de teste, não restaurar histórico
real para CI nem anexar imagens ou fotogramas. Testar num ARM64 de entrada
e noutro aparelho representativo se disponíveis; anotar lacunas sem
inferir compatibilidade geral.

| Área | Verificação física | Critério |
| --- | --- | --- |
| Arranque | Instalação de teste e abertura a frio, online e em modo avião. Abrir guia, treino e histórico. | Sem encerramento inesperado nem ecrã em branco; treino manual funciona mesmo sem câmara. |
| Primeiro treino | Instalação limpa: escolher toque e depois repetir numa instalação limpa com prévia lateral. Testar recusar permissão, voltar ao toque, segundo plano e um rascunho existente. | Nenhuma lente ou gravação antes da ação explícita; a prévia não conta; volta ao toque conservando as repetições; a retoma tem prioridade. Cronometrar 30–60 s sem confundir com um teste sintético. |
| Contagem | Em Treino, duas séries de 10 clássicas completas com descanso de 60 s, repetidas em perfil nítido e fluido. Comparar com uma contagem de referência. | 10/10 por série, 20 no total, sem duplicações; ecrã ativo durante treino; câmara desliga no descanso e volta uma vez no fim, só com a opção ativa e app em primeiro plano. |
| Interrupções | Rodar, alternar entre apps durante a pausa e depois do prazo mas antes da posição inicial, negar permissão e testar a saída manual. Repetir com auto-retoma desativada. | Não abrir a lente no fundo nem rearmar ao regressar de uma retoma automática interrompida; sem contar uma meia repetição atravessando a interrupção; prazo de pausa atualizado logo ao regressar, sem aviso atrasado; saída manual sempre acessível. |
| Diagnóstico | Abrir a prévia após negar permissão e no laboratório. Verificar uma cópia explícita num destino local de teste. | Prévia sem dados de treino ou do aparelho; cancelar não altera a área de transferência; mensagem de sucesso só depois da cópia. |
| Voz | Em modo avião, testar amostra, contagem e fim de pausa com voz portuguesa local e sem uma voz elegível. Alternar para Silencioso enquanto a amostra está pendente ou a tocar, e testar segundo plano. | Só é pedida uma voz que o motor declara instalada e local; sem pedidos de instalação; som de reserva quando indisponível; sem voz em segundo plano nem duplicar avisos. |
| Cadência | Ativar no menu de qualidade. Usar referência local de vídeo com tempos anotados manualmente ou sequência controlada, sem enviar o vídeo. Separar séries com boa visibilidade de casos com braço oculto ou fotogramas espaçados. | Publicar duas medidas independentes: proporção de repetições com estimativa e erro absoluto face ao tempo de referência. Anotar tamanho da amostra, perfil, aparelho e casos rejeitados. Sem estimativa quando os requisitos de continuidade falham. Não extrapolar precisão nem amplitude de uma só série. |
| Guia 3D | Arranque a frio em modo avião; abrir as quatro variantes, reproduzir, pausar e repor; alternar e fechar várias vezes durante carregamento. | Recurso encartado abre sem rede; sem fecho inesperado nem reprodução automática; se falhar, a alternativa textual permanece. |
| Acessibilidade | TalkBack, ampliação do texto a 200%, ecrã estreito e rotação quando disponível; testar Treino, pausa, guia e temporada. | Botões têm nomes claros; leitura/eventual anúncio sem duplicação; o contador indica valor e uma ação, desaparece da navegação durante a pausa e volta após retomar. Nenhum controlo necessário fica encoberto pela barra do sistema. |
| Cartão privado | Escolher métricas, rever, cancelar e voltar a guardar PNG num destino local de teste. Reabrir a imagem. | 1080 × 1350 e apenas os indicadores escolhidos; cancelar não anuncia sucesso; sem efeito sobre histórico ou partilha automática. |
| Privacidade e dados | Inspecionar permissões efetivas do APK. Exportar/reimportar apenas dados de teste e verificar sessão, séries e histórico. | Sem permissão de gravação de áudio; nenhuma imagem, ângulo bruto ou tempo de cadência neste formato de cópia. Importação repetida não duplica entradas. |
| Desempenho | Registar resolução real de pré-visualização/análise, ritmo de amostras e alterações de fluidez/temperatura durante uma sessão semelhante entre perfis. | Comunicar medições e falhas por aparelho, sem prometer qualidade máxima ou melhorias térmicas gerais só com testes de código. |

O [ensaio Android isolado de SQLite](ENSAIO_RECUPERACAO_SQLITE_ANDROID.md) prepara as falhas de reserva e quota sem tocar na instalação diária.
A migração SQLite ativa tem uma validação independente: manter o snapshot
antigo até verificação, simular interrupção e falta de espaço num ambiente
de teste, confirmar recuperação sem duplicar ou perder rascunhos.
Não ligar a migração num APK de entrega antes de testar o retorno ao
formato anterior. Uma falha de arranque, perda de dados, câmara ligada
em fundo ou contagem errada bloqueia a entrega como versão final.
