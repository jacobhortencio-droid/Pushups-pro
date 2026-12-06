# Segurança e privacidade
Reportar vulnerabilidades por canal privado ao proprietário; não publicar dados, conteúdos de ficheiros ou segredos em issues.

- A app conta com a câmara sem microfone. O workflow verifica as permissões do APK, não só do manifesto fonte.
- O Android lê/escreve apenas o documento escolhido pelo utilizador, sem acesso geral ao armazenamento. "Local" significa sem servidor da app; o Android pode oferecer fornecedores de armazenamento do próprio utilizador.
- JSON/CSV são texto não cifrado: incluem histórico pessoal, não imagens, credenciais, rascunhos ou configurações. Usar localização de confiança. Importar exige prévia; ficheiros inválidos não são aplicados e um conflito não substitui o registo local.
- Manter chaves fora do código e do chat. APKs beta usam assinatura de teste: não distribuir como produção. Rever backup do sistema e tráfego do SDK antes de prometer ausência de qualquer telemetria.
