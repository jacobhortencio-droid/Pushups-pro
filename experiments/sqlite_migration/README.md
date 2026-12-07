# SQLite em sombra, ainda não é a base da app

- O Dart valida a origem em modo de leitura e seleciona só as chaves de treino/rascunho. A sombra preserva os bytes UTF-8, incluindo sessões diferentes com o mesmo ID legado; não recupera rascunhos, reatribui XP ou substitui dados.
- Só uma chamada explícita a `SqliteMigrationShadow.stageCurrent()` numa sessão Flutter debug para Android pode escrever. Não há chamada no arranque, ecrã, menu ou operação disponível na app em produção. A classe Java é compilável no source set principal e pode estar presente num binário release, mas a Activity não regista o canal quando o Android não está marcado como `FLAG_DEBUGGABLE`.
- A ponte grava numa base separada em `noBackupFilesDir`, sem permissões novas. Verifica o SHA-256 e os limites, escreve marcador e BLOBs na mesma transação, compara os BLOBs por blocos e repete a leitura numa ligação nova de só leitura. Repetir exatamente o mesmo pedido não cria duplicados. Uma origem diferente não substitui a sombra.
- Uma cópia está limitada a 32 MiB no transporte; uma origem acima do limite permanece no armazenamento original. O Dart relê a origem antes da entrega e depois do recibo nativo. Cada leitura aguarda as escritas de treino e rascunho já enfileiradas no mesmo isolate. O I/O nativo não congela os treinos. Se os dados mudarem, não retorna sucesso: a sombra eventualmente gravada fica isolada. Não é uma barreira entre processos nem autoriza cutover; a promoção exige exclusão mútua durante toda a troca e uma estratégia explícita de recuperação e reversão. O armazenamento ativo continua em SharedPreferences.

## Evidência reproduzível (sem APK)

- `flutter test test/sqlite_migration_source_test.dart test/sqlite_migration_shadow_test.dart` verifica o parser e transporte real da fronteira do Dart, com resposta nativa simulada.
- `python3 -m unittest discover -s experiments/sqlite_migration -v` testa o protótipo separado.
- `bash experiments/sqlite_migration/host/run_host_checks.sh` compila o Java da ponte contra a API Android 35 e o embedding Flutter fixado e executa o mesmo código de transação com JDBC e SQLite real em ficheiros temporários, usando substitutos mínimos das APIs Android de base de dados. Dois cenários encerram um processo Java sem executar a limpeza (antes do commit e depois do commit, antes do recibo). O processo seguinte verifica que a escrita parcial não sobreviveu ou que a cópia completa é reutilizada sem alteração. Não é execução num dispositivo Android. As variáveis de entrada e versões das ferramentas estão no script; os JARs são exclusivamente ferramentas locais de teste, não dependências do app.

## Índice experimental do histórico

O ensaio Python/SQLite materializa apenas o resumo paginável do histórico a
partir de uma sombra já validada pelo Dart. Não abre a base ativa, não regista
um canal Android e não faz parte do caminho de execução da app. v2 prevalece
sobre as cópias v1; a posição na origem distingue IDs legados repetidos.
O ecrã Flutter atual continua a usar o seu índice em memória.

- Os resumos e o marcador de projeção entram numa transação separada dos
  originais, que não são regravados. Antes de usar, verificar os bytes e
  todas as linhas numa nova ligação de só leitura. Uma projeção divergente
  é recusada, nunca reparada automaticamente. A verificação é por reabertura,
  não por página; o ensaio pressupõe um ficheiro independente e imutável.
- Cada página usa um cursor da mesma impressão digital da sombra e ordena por
  dia local descendente, preservando a ordem original dentro do dia. A
  consulta usa índice e intervalo, sem carregar os detalhes de cada treino.
- A suíte testa 10 000 linhas fictícias, repetição de IDs, alteração de bytes,
  interrupção de processo antes/depois do commit e nova abertura. O cenário
  partilhado com Flutter mantém marcações explícitas, XP e um rascunho
  aposentado sem os converter em eventos. Estes números demonstram correção
  do ensaio, não tempos de arranque ou desempenho num telemóvel.

## Comparação pelo canal de desenvolvimento Android

A operação explícita `SqliteMigrationShadow.verifyCurrentHistory()` envia
o snapshot validado e os resumos já ordenados pelo mesmo critério de Progresso.
Só funciona na configuração depurável existente; não é chamada no arranque
nem por um ecrã. O canal devolve apenas contagens e o recibo de origem.
A shadow continua em `noBackupFilesDir` e não pode substituir a origem.

O Java introduz o índice e o respetivo marcador numa transação após conferir
o snapshot. Cada página de até 40 linhas é comparada com a ordem esperada,
incluindo posição, data, identificador e total; confirma também a ausência de
linhas a mais. O verificador usa dois intervalos de índice ao mudar de dia, sem
depender de comparações de tuplos do SQLite. Reabre o ficheiro em só leitura
para verificar de novo. Se a app mudou entretanto, o Dart rejeita o recibo.
Esta análise é limitada a 50 000 linhas, IDs até 1 KiB/8 MiB no total e
originais até 32 MiB; uma recusa mantém a origem ativa.

O harness compila as fontes Java contra o SDK e usa SQLite/JDBC no computador
para testar as transações e as páginas. Os testes Flutter simulam o canal,
verificam a ordem e conferem a conservação dos dados de origem. O canal não
chegou a ser executado num Android instalado nesta fase; falta medir a
transferência pelo canal e a leitura em hardware, incluindo os limites de
memória. Não utilizar este ensaio como autorização para promoção automática.

## Retomar com uma origem mais recente

Se um treino for guardado entre duas tentativas, o Android reserva outro
ficheiro em `noBackupFilesDir`, identificado pela impressão digital validada.
Uma interrupção logo após reservar o ficheiro, ou após confirmar os bytes mas
antes de indexar o histórico, permite completar a mesma cópia em nova tentativa.
O ficheiro de uma origem anterior e a antiga sombra de nome fixo não são
modificados. O recibo de uma origem alterada continua a ser rejeitado pelo Dart.

A reserva é serializada entre motores/processos e limitada a três cópias novas
por instalação de desenvolvimento (a antiga, se existir, fica à parte). Ao
chegar a esse limite, uma origem nova recebe `shadow_capacity`. As cópias
existentes continuam verificáveis; nenhuma é removida automaticamente.
Usar instalações de desenvolvimento e dados fictícios. O limite contabiliza
reservas interrompidas, que podem ser reutilizadas para a mesma origem.
Este mecanismo não atribui estado ativo a nenhuma cópia e não é uma promoção
ou reversão de armazenamento de produção.


## Falta de espaço sem ativar a migração

Se o SQLite recusar a escrita por falta de espaço, o diagnóstico devolve
`shadow_no_space` sem caminho, conteúdo, nem erro interno. Uma falha a
terminar a transação não substitui a falha original. O histórico ativo e os
rascunhos continuam em SharedPreferences. Não apagar bases ou dados de
treino para forçar a migração: numa instalação de teste, libertar espaço e
repetir a mesma operação. Se a origem mudou, só o candidato correspondente
aos novos dados pode receber um recibo de verificação.

O harness usa a quota de páginas da própria base SQLite para provocar
`SQLITE_FULL` sem encher o disco do computador. Verifica a falha a gravar
uma nova cópia e a criar o índice, a preservação da cópia anterior e
o sucesso ao repetir sem quota. A falta de espaço do Android instalado
não foi testada neste ensaio.


O limite total de 32 MiB é verificado em UTF-8 antes de criar os buffers
da cópia, decodificar o JSON ou chamar o canal Android. Os bytes já lidos
pelo serviço de preferências continuam em memória. Os testes distinguem
caracteres multibyte de unidades UTF-16, rejeitam pares incompletos e mantêm
a mesma impressão digital para uma origem aceite.


## Ensaio instalado isolado

Ver [Ensaio Android da recuperação SQLite](../../docs/ENSAIO_RECUPERACAO_SQLITE_ANDROID.md).
A opção de Gradle usa um ID separado só no debug. O runner nunca escreve
preferências noutro pacote e recusa uma origem que não seja vazia nem a
fixture já conhecida. As falhas de reserva partilham as verificações com
o harness de computador; o runner Android acrescenta uma quota de páginas
à cópia temporária. Ainda falta correr num Android instalado.
