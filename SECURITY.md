# Segurança e privacidade
Reportar vulnerabilidades por canal privado ao proprietário; não publicar dados, conteúdos de ficheiros ou segredos em issues.

- A app conta com a câmara sem microfone. O workflow verifica as permissões do APK, não só do manifesto fonte.
- O Android lê/escreve apenas o documento escolhido pelo utilizador, sem acesso geral ao armazenamento. "Local" significa sem servidor da app; o Android pode oferecer fornecedores de armazenamento do próprio utilizador.
- As cópias não são cifradas: histórico é JSON/CSV, preferências e rotinas personalizadas ficam num JSON separado. Nenhuma contém imagens, credenciais, rascunhos ou identificador de dispositivo. Usar localização de confiança. A importação exige prévia e consentimento; ficheiros inválidos não são aplicados nem rotinas locais substituídas.
- Manter chaves fora do código e do chat. APKs beta usam assinatura de teste: não distribuir como produção. Rever backup do sistema e tráfego do SDK antes de prometer ausência de qualquer telemetria.

## Backups do sistema, retenção e transporte
- O manifesto desativa Auto Backup. As regras excluem os domínios privados no Android 11 e anterior e, no Android 12 e posterior, tanto em backup cloud como em transferência Android↔Android. Isto não elimina cópias feitas por versões antigas nem os ficheiros exportados. Esta política foi verificada na fonte; falta validar o pacote e o comportamento de fabricantes.
- O utilizador escolhe o destino do JSON/CSV no seletor Android. O conteúdo pode permanecer nesse destino depois de apagar dados na app; não há sincronização nem revogação do ficheiro exportado. O fornecedor poderá escrever parcialmente um documento se a escrita for interrompida: verificar que o ficheiro abre antes de desinstalar ou apagar a origem.
- A configuração Android bloqueia HTTP em claro sem exceções. O guia 3D serve os recursos do pacote a partir de uma origem sintética, dentro do WebView, sem abrir um servidor na rede ou no telemóvel. As rotas são fixas e a página limita pedidos e navegação. O tráfego do APK final e o arranque offline continuam a exigir validação em dispositivo.
- Verificação sem APK: `python3 scripts/test_android_policy.py -v`. O manifesto empacotado, o arranque offline do guia e a transferência por sistema/dispositivo são verificações distintas.

- A estimativa opt-in de cadência é transitória na câmara: não inclui fotogramas brutos, imagens ou posições no histórico ou nos ficheiros exportados, e não acrescenta tráfego.

- O diagnóstico da câmara tem uma prévia local com uma lista fixa de dados técnicos. Só coloca o texto na área de transferência quando a pessoa toca em «Copiar relatório». Não recolhe identificadores nem conteúdo do treino e não envia o relatório.

- Os pacotes Android vendorizados têm versão, origem, licença e diferenças em [Dependências Android](docs/DEPENDENCIAS_ANDROID.md). O CI de qualidade valida a integridade sem executar o código dos arquivos de origem.

- A voz opcional entrega apenas contagens e mensagens fixas ao motor do Android. A app seleciona vozes portuguesas que o motor declara instaladas e locais, e não solicita instalações. A opção não passa para outro aparelho ao importar a cópia portátil v2.

- O cartão de evolução não seleciona métricas por defeito. A app entrega ao seletor de documentos um PNG limitado, com apenas os agregados escolhidos, sem nomes, datas exatas, imagens da câmara ou histórico detalhado. O fornecedor escolhido pode sincronizar o ficheiro.

- O instalador opcional fica fora da compilação padrão. O Android revê integridade, pacote, versão e certificado antes de abrir um instalador do sistema, com acesso temporário de leitura só ao APK; não há instalação silenciosa. A confirmação e a preservação de dados requerem ensaio no dispositivo.

- A distribuição Android opt-in recusa credenciais incompletas, certificado Android Debug e divergência de ID ou certificado entre a compilação e o atualizador. Segredos de assinatura não entram nos parâmetros Flutter nem no repositório.

- O canal local de ensaio exige um APK opt-in com ID `.upgradelab` e configuração de laboratório no manifesto. A build de distribuição não lê essa pasta. O ficheiro local é considerado não confiável e passa pelos mesmos limites, SHA-256, assinatura, pacote, versão e confirmação Android.
