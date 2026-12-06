# LaraHack

LaraHack is a Laravel-style HTTP and database framework for Hack. It includes application bootstrapping, typed singleton services, middleware, form requests, route model binding, migrations, and schema-generated models. The example exposes JSON endpoints for creating, listing, and fetching users.

## Run the example

Use HHVM with the async MySQL and PDO SQLite extensions. Model generation uses Python 3 and Hakana. The runtime targets use the checked-in generated models. Run these commands from the repository root with the HHVM binary on your PATH.

```sh
make migrate
make serve
```

```sh
curl -i -H 'Content-Type: application/json' -d \
  '{"id":1,"name":"Ada","email":"ada@example.org"}' http://127.0.0.1:8080/users
curl http://127.0.0.1:8080/users/1
```

Both targets compile the Hack sources into `build/hhvm.hhbc` and run HHVM in repo-authoritative mode. Use `make hhbc` to build the bytecode on its own.

The default database is `example/app.sqlite`. Set `DB_DATABASE` to choose another file. For MySQL, set `DB_CONNECTION=mysql`, `DB_HOST`, `DB_PORT`, `DB_DATABASE`, `DB_USERNAME`, and `DB_PASSWORD` before running migrations and starting the server. The MySQL database must already exist.

## Typed queries

The example assumes `$db` is a `Lara\Database`. Import `App\Models\Users` and `Lara\Direction`.

```hack
$users = Users::query($db);
$summary = await $users->between(#score, 10, 50)
  ->like(#name, 'A%')->orderBy(#id, Direction::DESC)->limit(20)->getSummary();
// vec<UsersSummary>, with required id and name fields

$names = await $users->whereIn(#id, vec[1, 2])->pluck(#name); // vec<string>

await $db->transaction(async $tx ==> {
  await Users::insert($tx, shape('id' => 2, 'name' => 'Bea', 'email' => 'bea@example.org'));
  await Users::query($tx)->eq(#id, 2)->update(shape('score' => 12));
});

$ada = await Users::find($db, 1);
if ($ada is nonnull) {
  $titles = await Users::posts($db, $ada)->orderBy(#id)->pluck(#title);
}
$postsByUser = await Users::loadPosts($db, await $users->get());
```

Column labels carry the table and value type. Builders return clones, so two queries can branch from the same base. Read APIs include typed projections, counts, offset pagination, and primary-key chunks. `chunkById` awaits the consumer once per page in ascending primary-key order. `paginate` runs a count and a select. Bind the query to a transaction when the two reads need a shared database snapshot.

Generated writes accept separate insert and update shapes. Updates and deletes require a predicate. Bulk inserts use one multi-row statement and require matching field sets across rows. Upserts use the driver's conflict syntax. A has-many relationship returns a composable typed query. Its generated loader fetches children for a set of parents in one query and includes empty groups.

## Database execution

MySQL uses `AsyncMysqlClient::connect` and `AsyncMysqlConnection::queryAsync`. Each statement builds a native query tree with typed value and identifier placeholders. SQLite prepares and executes statements on a request-local PDO connection. Its query API is awaitable, and PDO executes each statement synchronously on the request thread. File-backed SQLite and `:memory:` both retain connection state between statements.

Each `Database` serializes its connection's commands. A transaction holds its queue position through commit or rollback. Use the supplied `$tx` for every operation in the callback. A failed statement rolls back the transaction even when the callback catches its exception. Scoped executors expire when the callback returns. Await `close()` in a `finally` block to release the connection. SQLite yields while waiting for a lock on a standalone statement or transaction boundary (up to 60 seconds). A busy statement inside a managed transaction rolls back through the usual transaction error path.

The query builder renders predicates as checked MySQL format strings and SQLite prepared statements. Use `Sql::raw` for literal SQL syntax, `Sql::identifier` for identifiers and `Sql::value` for data. MySQL's native format parser expects data, including quoted string literals, to come through value placeholders. One localized Hack suppression forwards an already checked literal format string to HHVM's native query constructor. Hakana checks for PHP standard-library calls with HSL equivalents.

## Schema and migrations

Put one CREATE TABLE snapshot in each `database/schema/<table>.sql` file. A same-named JSON sidecar accepts `class_name`, `update_skip_fields`, `skip_insert`, `skip_update`, `column_sets`, `belongs_to`, and `has_many`. The generator reads column order, defaults, nullability, auto-increment markers, and single or compound primary keys. It accepts common SQLite and MySQL declarations, including backticked identifiers and MySQL index annotations. It handles a defined DDL subset and rejects unknown column types. Each table has a directory under `generated/` containing its model, query, field enum, and a `types.hack` for its row and write shapes. The generator formats these files with `hakana format`.

```sh
bin/models
bin/models --table users
bin/models --check
```

Row fields are required, including nullable fields. Generated insert fields become optional for nullable, defaulted, and explicitly auto-incrementing columns. SQLite's implicit rowid inference is outside the generator's DDL subset. Integer columns map to Hack `int`, approximate numerics to `float`, and text, binary, date, JSON and decimal columns to `string`. For exact decimals in SQLite, use TEXT storage to preserve precision. The HHBC build automatically includes new models.

Keep migration history in `App\migrations()` and update the model snapshots when the schema changes. Migration IDs are recorded once. SQLite migrations acquire a write transaction. MySQL migrations acquire a database-specific advisory lock. MySQL implicitly commits DDL, so write restartable migration statements such as `CREATE TABLE IF NOT EXISTS`.

## Verification

```sh
make verify
DB_DATABASE=larahack_test DB_USERNAME=larahack DB_PASSWORD=... make test-mysql
```

`make check-format` runs the same read-only Hakana formatting check as CI, including generated models and negative fixtures.

`make verify` checks formatting, checks the project with `hh check` and Hakana, verifies that both checkers reject nine invalid API calls (including passing a runtime string to `Sql::raw`), checks generated-file drift, and runs the generator, SQLite, migration, and HTTP tests. The concurrency test also checks that the Hack scheduler resumes while a MySQL query is still running. The MySQL integration target creates connection-local temporary tables. It requires a database account with permission to create them.

Set `HH_BIN`, `HHVM_BIN`, and `HAKANA_BIN` to use specific binaries. The default Hakana path is `../hakana/target/release/hakana`. When HHVM and Hakana are on different machines, run `make check-hh test-runtime` in the HHVM environment and `make check-hakana test-models` on the host.

### GitHub Actions

Pushes to main run the database and HTTP suites on a native ARM64 runner using the shared HHVM image pinned in [ci/hhvm-image](ci/hhvm-image). The test image adds Python and Make. A disposable MySQL 8.4 service backs the MySQL tests. Its readiness check authenticates the test account over TCP. The pinned HHVM client's connection to a fresh `caching_sha2_password` account timed out until a MySQL client had authenticated it and populated the server's authentication cache. CI verifies connections with that cache populated. The Hakana job builds the pinned checker on its first run and caches the binary. It also runs on pull requests.

The runtime job assumes the repository's dedicated ECR pull role using GitHub OIDC. The repository variables `AWS_REGION` and `AWS_RUNTIME_PULL_ROLE_ARN` select the AWS region and role. The [role template](ci/ecr-role.yml) records the main-branch trust and the permissions for the shared runtime repository.

## Design references

The application builder, route registration, and schema-backed model interfaces draw on the Laravel Rust application skeleton. [Laravel Rust](https://github.com/laravel/rust)

The MySQL driver follows HHVM's native async connection and query APIs. [HHVM asynchronous extensions](https://docs.hhvm.com/hack/asynchronous-operations/extensions/)
