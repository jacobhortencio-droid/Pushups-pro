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
