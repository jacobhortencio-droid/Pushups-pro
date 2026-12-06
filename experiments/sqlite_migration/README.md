# SQLite em sombra, ainda não é a base da app

- O Dart valida a origem em modo de leitura e seleciona só as chaves de treino/rascunho. A sombra preserva os bytes UTF-8, incluindo sessões diferentes com o mesmo ID legado; não recupera rascunhos, reatribui XP ou substitui dados.
- Só uma chamada explícita a `SqliteMigrationShadow.stageCurrent()` numa sessão Flutter debug para Android pode escrever. Não há chamada no arranque, ecrã, menu ou operação disponível na app em produção. A classe Java é compilável no source set principal e pode estar presente num binário release, mas a Activity não regista o canal quando o Android não está marcado como `FLAG_DEBUGGABLE`.
- A ponte grava numa base separada em `noBackupFilesDir`, sem permissões novas. Verifica o SHA-256 e os limites, escreve marcador e BLOBs na mesma transação, compara os BLOBs por blocos e repete a leitura numa ligação nova de só leitura. Repetir exatamente o mesmo pedido não cria duplicados. Uma origem diferente não substitui a sombra.
- Uma cópia está limitada a 32 MiB no transporte; uma origem acima do limite permanece no armazenamento original. O Dart relê a origem antes da entrega e depois do recibo nativo. Se os dados mudarem, não retorna sucesso: a sombra eventualmente gravada fica isolada. Isto não congela os escritores nem autoriza cutover; a promoção exige uma barreira de escrita e uma estratégia explícita de recuperação/rollback. O armazenamento ativo continua em SharedPreferences.

## Evidência reproduzível (sem APK)

- `flutter test test/sqlite_migration_source_test.dart test/sqlite_migration_shadow_test.dart` verifica o parser e transporte real da fronteira do Dart, com resposta nativa simulada.
- `python3 -m unittest discover -s experiments/sqlite_migration -v` testa o protótipo separado.
- `bash experiments/sqlite_migration/host/run_host_checks.sh` compila o Java da ponte contra a API Android 35 e o embedding Flutter fixado e executa o mesmo código de transação com JDBC e SQLite real em ficheiros temporários, usando substitutos mínimos das APIs Android de base de dados. Não é execução num dispositivo Android. As variáveis de entrada e versões das ferramentas estão no script; os JARs são exclusivamente ferramentas locais de teste, não dependências do app.
