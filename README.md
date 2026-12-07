# Hacklar

PHP Laravel is the compatibility target. Ported framework classes keep Laravel's names: they live under `src/Illuminate` in the `Illuminate\…` namespace, mirroring the PHP source paths, and the parity audit pairs each one with its PHP declaration. The `Laravel\…` namespace under `src/Laravel` holds features taken from Laravel's other first-party code that `laravel/framework` lacks, named after the Laravel Go and Rust packages they follow, such as `Laravel\Search` and `Laravel\Workflow`. APIs that only exist in the Hack version use `HackCompat\…` under `src/HackCompat` when they are permanent (see its README), and `Hacklar\…` in `packages/hacklar-extensions` while their area is still being ported. Approved adaptations include native asynchronous MySQL, PDO SQLite, XHP views, typed model fields, and whole-row `save()` for existing mutable models.

`laravel-parity.json` pins the PHP reference to a commit and records source and method inventories. Run `bin/laravel-parity --check` to verify canonical paths and declarations, or `bin/laravel-parity --report` to inspect source links, unmatched method names, and framework files that still need mappings. The migration is incomplete; unmatched methods and dependencies on extension helpers remain visible in that report.

Hacklar is a Laravel-style HTTP and database framework for Hack. It includes application bootstrapping, typed singleton services, middleware, form requests, route model binding, migrations, and schema-generated models. The example exposes JSON endpoints for creating, listing, and fetching users.

To upgrade, replace `Illuminate\…` imports and qualified class references with `Hacklar\…`. Older extensions that used `Lara\…` also use `Hacklar\…`. Regenerate models with `make models` and rebuild the HHVM repo with `make hhbc`. Migrate or invalidate cache entries and sessions containing objects serialized with an old class name. Migrate any such objects you encrypted for durable storage.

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

The example assumes `$db` is a `\Illuminate\Database\Connection`. Import `App\Models\Users` and `Hacklar\Direction`.

```hack
$users = Users::query($db);
$summary = await (clone $users)->whereBetween(#score, 10, 50)
    ->whereLike(#name, 'A%')->orderBy(#id, Direction::DESC)->limit(20)->getSummary();
// vec<UsersSummary>, with required id and name fields

$names = await (clone $users)->whereIn(#id, vec[1, 2])->pluck(#name); // vec<string>

await $db->transaction(async $tx ==> {
    await Users::insert($tx, shape('id' => 2, 'name' => 'Bea', 'email' => 'bea@example.org'));
    await Users::query($tx)->where(#id, 2)->update(shape('score' => 12));
});

$ada = await Users::find($db, 1);
if ($ada is nonnull) {
    $ada->name = 'Ada Lovelace';
    await $ada->save();
    await $ada->update(shape('score' => 12));
    await $ada->refresh();
    $name = $ada->name; // string
}
$postsByUser = await Users::loadPosts($db, await $users->get());
```

For a single string primary key, set `generated_key` to `uuid4`, `uuid7` or `ulid` in the model configuration to generate a key when the insert omits it. Supplying a key preserves its value. Column labels carry the table and value type. Builders mutate the current query, as in PHP Laravel. Clone a query explicitly before branching from it. Read APIs include typed projections, counts, offset pagination, and primary-key chunks. `chunkById` awaits the consumer once per page in ascending primary-key order. `paginate` counts matches and fetches the requested page when matches exist. Use `simplePaginate` for offset pages without a count, or `cursorPaginate` for forward and backward navigation over indexed, non-null columns. Finish a compound cursor order with a unique key. `Pagination` reads a named page parameter and builds links with optional query-string preservation. Bind the query to a transaction when the two reads need a shared database snapshot.

Eloquent pagination returns Laravel-style paginator objects. Call `items()` for the attached models and `nextPageUrl()` or `previousPageUrl()` for navigation. The first pagination argument is the page size, which defaults to the model's `getPerPage()` setting. Pass an explicit page or cursor using that argument's name. During HTTP requests the paginator reads its named page or cursor input and uses the request path. Call `withQueryString()` on either paginator to keep active filters in its links. `Hacklar\EloquentRows` provides the earlier row and metadata shapes for callers that use them.

Call `links()` or `render()` for XHP pagination controls. Length-aware paginators render numbered pages and expose the same link data through `linkCollection()`. Use `onEachSide()` to adjust the number of neighboring page links. Simple offset and cursor paginators render previous and next controls.

Pass an XHP view callback and optional view data to either method. The callback receives the paginator's navigation interface, the link vector, and the view data. Set a default with `Paginator::defaultView()` for numbered controls or `Paginator::defaultSimpleView()` for both simple offset and cursor controls. Pass `null` to restore the built-in view.

Pass an item projection to `toArray()` or `toJson()` to export a paginator's data and navigation fields. For example, `$page->toArray($user ==> shape('id' => $user->id))` retains the pagination metadata and selects only the ID from each result.

Generated writes accept separate insert and update shapes. Updates and deletes accept unfiltered queries, as in PHP Laravel. Bulk inserts use one multi-row statement and require matching field sets across rows. Upserts use the driver's conflict syntax. Direct relationships return typed objects such as `HasMany` and `BelongsTo`. Use `getResults()` for the relation's result and `getQuery()` to add typed filters. Batched loaders collect results for keyed parents and include empty groups for missing children.

Generated direct relationships also have typed model relation labels. For an attached user, `await $user->getRelationValue(UsersRelations::posts)` loads and caches the posts. `await $user->load(UsersRelations::posts, UsersRelations::topPost)` eagerly reloads both relations on the same model. Use the same nested labels with model `load()` and `loadMissing()`. `loadMissing()` keeps cached parents, children, empty collections, and null values while fetching missing descendants. `relationLoaded()` checks the cache and `getRelation()` reads it. `refresh()` reloads the attached row and its cached relationships.

Use `Users::query($db)->with(UsersRelations::posts)->get()` to eager load direct relationships for the returned models in batches. `without()` removes selected relation labels and `withOnly()` replaces the selection. Pagination items carry the same loaded relations. To load a nested path, use `UsersRelations::posts->with(PostsRelations::author)` as the argument to the query’s `with()`. Multiple paths share the batches and cached model instances for their common prefixes. `without(UsersRelations::posts)` removes the posts selection and its nested paths.

Use `$query->callScope($q ==> $q->where(#score, 10, Hacklar\Comparison::GT))` to apply a typed local scope. Pass several synchronous callbacks to `scopes()` to apply them in order. Each callback receives the current concrete query. It may capture typed arguments and set ordering or limits. Predicates it adds form their own group.

Declare a model instance method with `<<Scope>>` from `Illuminate\Database\Eloquent\Attributes` or use a `scopeMethod()` declaration. To apply it with `callNamedScope<ModelClass>('method', $callback)`, pass a callback that receives the query model and builder and can capture typed arguments for the method. The query checks the model type and scope declaration before calling the callback and groups the predicates it adds.

Use `firstOrFail()` to require a matching model or `sole()` to require exactly one. Both work on generated queries and direct relations. Keyed models also expose `findOrFail()` with the same typed arguments as `find()`. HTTP handlers render a missing model as a 404. `sole()` raises `MultipleRecordsFoundException` when at least two rows match.

Generated models extend `Illuminate\Database\Eloquent\Model`. Ordinary reads, including `find`, `get`, `first`, and pagination items, return attached models. `create` returns an attached model for tables that support instance inserts. Scalar columns use mutable, typed public properties named after their SQL columns. Typed `getAttribute(#name)` and `setAttribute(#name, $value)` also work with property-backed columns and provide access to encrypted attributes and schema names reserved by the framework. Use a `readonly Users` parameter when a function only inspects a model. References share in-place edits, and an explicit `clone` gives you a separate model with its own column values.

Use `attributesToArray()` for a cast-aware projection of model attributes. A subclass can define `HIDDEN` and `VISIBLE` defaults, and `makeHidden()` and `makeVisible()` adjust the individual instance. A hidden field takes precedence over the visible list. The projection filters hidden columns before casting them, including encrypted columns. Use `toArray()` to include loaded relationships or `relationsToArray()` for the relationships alone. Visibility uses the relation’s declared name. Relationship keys in the result use snake case by default. Circular references contribute the repeated model’s attributes.

Generated models discover export casts from SQL types. `JSON` decodes to Hack containers, `BOOLEAN` exports a bool, decimal columns preserve their declared scale, and date and datetime columns export ISO timestamps. Public properties, column labels, and writes use the typed storage values. Override `casts()` for model defaults or call `mergeCasts()` for a single instance. Built-ins include `object`, `decimal:2`, `date`, `datetime`, `immutable_datetime`, and `timestamp`. Specify a date format after the colon to customize date serialization. Encrypted columns keep their configured storage codec.

Override `attributeAccessors()` in a model subclass to bind export names to typed methods. An accessor for a stored column takes precedence over its export cast. Use `<<Appends('display_name')>>` from `Illuminate\Database\Eloquent\Attributes` or call `append('display_name')` on an instance to include a computed field. Use `setAppends()` to replace the list and `withoutAppends()` to clear it. Visibility applies before accessors run. Read computed values directly through the typed methods when working with a model, and use column labels or public properties for persisted fields.

Return `Attribute::get(() ==> $this->displayName())->shouldCache()` from `attributeAccessors()` to cache a scalar or nullable export value. `Illuminate\Database\Eloquent\Casts\Attribute` caches objects by default and supports `withoutObjectCaching()`. The cache belongs to the model instance and refreshes when its stored attributes change or its row is reloaded. Use cached accessors for values derived from model columns.

Override `attributeSetters()` with descriptors such as `$this->attributeSetter<string>(#name, (string $name) ==> Str\trim($name))` to normalize typed assignments through `setAttribute()`, `fill()`, and `update()`. Public property assignments retain their storage values directly.

Implement `Illuminate\Contracts\Database\Eloquent\CastsAttributes` to convert a scalar column without a custom encoder to a mutable value object. The cast's pure `set()` returns the scalar used for writes and dirty tracking. Bind the cast in model methods with `getClassCastableAttributeValue<?string, Bio>(#bio, $caster)` and `setClassCastableAttribute(#bio, $caster, $value)`, reusing the caster for repeated reads. Object edits are reflected in `getAttribute()`, dirty tracking, export, and whole-row saves. `update(shape(...))` keeps cached edits for other columns pending. A changed public backing column takes precedence if it conflicts with its cached object. Refreshing the row discards pending object changes, and cloning snapshots the pending scalar values for an independent copy.

For a value object backed by multiple columns, pair typed labels with `$this->pairCastColumns($this->castColumn(#name), $this->castColumn(#bio))`. The paired cast reads and writes a `(string, ?string)` tuple. Pairs can be nested to bind more columns. Pass the column group to `getClassCastableAttributeValues()` and `setClassCastableAttributes()`. Direct edits and partial updates take precedence on each affected column, and the other columns retain their pending cast values. Active cast bindings use distinct backing columns.

For an existing model, `save()` writes all schema-writable columns except primary keys, `id`, and the creation timestamp. It refreshes the configured update timestamp and reloads the saved row from the primary into the same object. `update(shape(...))` writes the accepted supplied fields and the update timestamp. It refreshes those fields from the primary and keeps other pending property edits dirty. For tables with a primary key, `fresh()` loads a separate model and `refresh()` reloads the same instance. Use `toRow()`, `findRow()`, or `Hacklar\EloquentRows` when a caller needs a shape.

Use `SelectQuery` for reports with joins, grouping, `HAVING`, or unions. Selections and predicates are composed from the same checked SQL fragments as model queries. The integration suite runs a grouped post-count report with a left join and union on both database drivers.

A `belongs_to_many` relation specifies the pivot table and both pivot keys alongside the local and target columns. The generated `$user->following()` returns a filterable query backed by a subquery against the follows table. Use `Users::loadFollowing` to eager-load a set of parents in bounded queries. For writable pivots keyed by the pair, `$user->followingLinks()` can attach, detach, or sync typed target IDs. Writes lock the owning row and commit as one transaction. Singular relationships have batched loaders. A has-many relation also generates a batched count helper such as `Users::countPosts($db, $users)`, including zero counts.

## Database execution

MySQL uses `AsyncMysqlClient::connect` and `AsyncMysqlConnection::queryAsync`. Each statement builds a native query tree with typed value and identifier placeholders. SQLite prepares and executes statements on a request-local PDO connection. Its query API is awaitable, and PDO executes each statement synchronously on the request thread. File-backed SQLite and `:memory:` both retain connection state between statements.

Each `Illuminate\Database\Connection` serializes its connection's commands. A transaction holds its queue position through commit or rollback. The supplied `$tx` and ordinary calls on the same connection join the current asynchronous transaction scope. Nested transactions use savepoints. Only an exception escaping the callback causes rollback; caught statement errors may be followed by a commit. The second transaction argument is the number of attempts for concurrency errors. Scoped executors expire when the callback returns. Await `close()` in a `finally` block to release the connection. SQLite yields while waiting for a lock on a standalone statement or transaction boundary (up to 60 seconds). A busy statement inside a managed transaction rolls back through the usual transaction error path.

The query builder renders predicates as checked MySQL format strings and SQLite prepared statements. Use `Sql::raw` for literal SQL syntax, `Sql::identifier` for identifiers and `Sql::value` for data. MySQL's native format parser expects data, including quoted string literals, to come through value placeholders. One localized Hack suppression forwards an already checked literal format string to HHVM's native query constructor. Hakana checks for PHP standard-library calls with HSL equivalents.

## Schema and migrations

Use `Users::query($db)->withCount(UsersRelations::posts)` or `withExists` to select relationship aggregates on attached models. Read a projection with `$user->getAggregate(UsersRelations::posts->count())`. The `withMin`, `withMax`, `withSum`, and `withAvg` methods take the related model’s field member. Pass a descriptor such as `UsersRelations::posts->count('published_posts', $scope)` to `withAggregate` to set an alias and apply typed related query constraints. Aggregates appear in `toArray()` and respect model visibility. Pagination uses the parent query’s rows and schema-column ordering. `refresh()` and whole-model saves reload the stored attributes and clear the projected snapshot.

Register a global scope with `Model::addGlobalScope('name', $callback)` or a typed `Scope` instance. The scope receives a builder with the model's column labels. Queries apply scoped conditions on a clone, and `withoutGlobalScope` or `withoutGlobalScopes` removes selected restrictions from a builder. Instance refreshes and queued model restoration use unscoped primary reads.

Declare scopes on a model subclass or a trait with `<<ScopedBy(VisibleUserScope::class)>>`. Each listed class implements `Hacklar\ModelScopeProvider` and returns a `ModelScopeRegistration::forModel<Users>()` with a callback that registers its scope on the supplied model. Declarations from the parent, subclass, and its directly used traits register in that order on the first construction of each concrete model. Programmatic registrations and query-level scope removal use the same registry.

Implement `Hacklar\ScopeExtension` when a global scope also configures builder behavior. Its `extend()` runs as each builder installs the scope. Define a typed macro with `QueryMacro::make<UsersFields, Users, int, int>('countAfterId')`, register its async callback with `macro()`, and invoke it with `await $query->callMacro($macro, $id)`. Removing the scope predicate keeps the operations already installed on that builder.

Use `afterQuery()` to observe or replace the hydrated models after eager loading. Callbacks can run synchronously or asynchronously. Return null to retain the current result or a vector to replace it. Pagination uses the transformed items and keeps the SQL total when available.

Set `soft_deletes` to `true` in a keyed, writable model's schema configuration to use its nullable `deleted_at` column. Set it to a column name to select a different nullable string column. Queries exclude soft-deleted rows by default. Use `withTrashed`, `withoutTrashed`, or `onlyTrashed` to control selection, `restore` to clear the deletion timestamp, and `forceDelete` to remove a row permanently. Writable queries also have `restoreOrCreate($key, $values)` and `createOrRestore($key, $values)`. The former looks up the key first. The latter attempts creation first. Both look up the key on the primary connection after a duplicate-key error and return the attached model after running its restore lifecycle. Composite keys use a typed shape of primary-key values. The creation values follow the model factory’s required fields and defaults. A create attempt inside a transaction uses a savepoint, so a failed attempt rolls back database writes made by its listeners.

Register Eloquent callbacks with lifecycle methods such as `Users::saving($callback)` or use `Users::observe(dict['created' => $callback])` for an observer map. Callbacks receive the live model. Return `null` to continue, `Hacklar\EventDecision::allow()` to finish a before-event and proceed, or `Hacklar\EventDecision::veto()` to stop a before-event and prevent the write. Async callbacks return the same values. A veto during an after-event only stops propagation. Use `saveQuietly`, `updateQuietly`, `deleteQuietly`, `touchQuietly`, or `withoutEvents` to suppress events in the current async operation.

Override `customModelEvents()` to map lifecycle names to `Hacklar\ModelEventDispatch::using($dispatcher, $factory)`. The factory builds a typed event from the model. Custom listeners run before named listeners, and an empty result falls back to the named listeners. After-commit listeners use the model connection’s active transaction.

Resolve `Hacklar\ModelEvents` from the application and register callbacks on its dispatcher to observe lifecycle events across models. `ModelLifecycleEvent::model<Users>()` returns the live model when its type matches. Application listeners run after the model’s exact listeners and use the same veto and transaction rules. HTTP and console kernels select their application’s dispatcher. For standalone operations, use `$app->runWithModelEvents($callback)`.

Use `Users::setEventDispatcher($dispatcher, $callback)` to replace the application-level dispatcher within a callback and its async work. `unsetEventDispatcher($callback)` suppresses model events within that scope. To remove model-specific callbacks for selected phases, use `Users::forgetModelEventListeners('saving', 'saved')`.

Use `<<ObservedBy(FirstObserver::class, SecondObserver::class)>>` on a model to register typed observer providers when it boots. Each provider implements `Hacklar\ModelObserverProvider` and builds its listener map with `ModelObserverRegistration::forModel<T>()`. Parent observers register first. You can also pass a provider’s registration directly to `observe()`.

Put one CREATE TABLE snapshot in each `database/schema/<table>.sql` file. A same-named JSON sidecar accepts `class_name`, `update_skip_fields`, `skip_insert`, `skip_update`, `column_sets`, `belongs_to`, `has_one`, `has_many`, and `belongs_to_many`. The generator reads column order, defaults, nullability, auto-increment markers, and single or compound primary keys. It accepts common SQLite and MySQL declarations, including backticked identifiers and MySQL index annotations. It handles a defined DDL subset and rejects unknown column types. Each table has a directory under `generated/` containing its model, query, field enum, and a `types.hack` for its row and write shapes. The generator formats these files with `hakana format`.

Generated models use their schema write fields as the default mass-assignment allowlist. Set `fillable` to replace the allowlist, or configure `guarded` to start with an empty allowlist and deny selected columns. Constructors, `create`, `fill`, and instance `update` apply those rules. Direct property assignments and typed `setAttribute` calls bypass mass-assignment restrictions. Enable `preventSilentlyDiscardingAttributes` to receive an exception when a model discards input.

Model inserts fill omitted `created_at` and `updated_at` string columns when the schema defines them. On an attached model, `save()` replaces the update timestamp with the current time and preserves the stored creation timestamp. A partial `update()` can explicitly supply the update timestamp. Set `timestamps` to `false` to disable automatic writes or map `created_at` and `updated_at` to custom columns. Raw inserts retain the SQL schema's required fields.

Bulk query updates fill the configured update timestamp when the column is writable and the update omits it. Explicit values, including null on nullable columns, take precedence. Query `touch()` updates only the configured update timestamp and returns the number of affected rows or null when automatic timestamps are unavailable. Pass a writable string field label such as `touch(#updated_at)` to select that field explicitly, including inside `withoutTimestamps()`.

For models with timestamps enabled, `upsert()` fills omitted optional insert timestamps. On conflict, the incoming update timestamp is used unless the changes shape supplies one. Non-nullable insert fields with no default are required in the upsert input.

Use `Users::query($db)->upsert($rows, vec[UsersFields::email])` or `Users::upsertMany($db, $rows, vec[UsersFields::email])` to write a batch. SQLite matches the selected unique columns. MySQL resolves conflicts against the table's unique indexes. By default, a conflict copies the writable fields supplied in the input. Pass a vector of field members as the final argument to select which incoming values to copy. An empty update vector inserts rows unless automatic timestamps supply an update column. Batch rows must share the same fields after automatic timestamps are filled.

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
DB_DATABASE=hacklar_test DB_USERNAME=hacklar DB_PASSWORD=... make test-mysql
```

`.hhconfig` sets four-space indentation for Hack. `make check-format` runs the same read-only Hakana formatting check as CI, including generated models, vendored Hack, and negative fixtures. Model, migration, and scaffold output follows the same config.

`make verify` checks formatting, checks the project with `hh check` and Hakana, verifies that both checkers reject invalid API calls (including passing a runtime string to `Sql::raw`), checks generated-file drift, and runs the generator, SQLite, migration, and HTTP tests. The concurrency test also checks that the Hack scheduler resumes while a MySQL query is still running. The MySQL integration target creates connection-local temporary tables. It requires a database account with permission to create them.

Set `HH_BIN`, `HHVM_BIN`, and `HAKANA_BIN` to use specific binaries. The default Hakana path is `../hakana/target/release/hakana`. When HHVM and Hakana are on different machines, run `make check-hh test-runtime` in the HHVM environment and `make check-format check-hakana test-models` on the host. CI pins a Hakana revision that supports recursive case types.

### GitHub Actions

Pushes to main run Hack type checks, SQLite and CLI tests, HTTP tests, Redis tests, and MySQL tests as five independent ARM64 jobs. Each uses [hhvm-runtime-v6](https://github.com/muglug/hhvm/tree/refs/tags/hhvm-runtime-v6), pinned by digest in [ci/hhvm-image](ci/hhvm-image). Buffered and streaming HTTP use native `curl_multi_await`; the 5 ms polling workaround has been removed. The no-socket DNS fallback follows HHVM's own cURL wrapper. The test image adds Python and Make. The Redis and MySQL jobs each start their own service. The MySQL readiness check authenticates the test account over TCP. The pinned HHVM client's connection to a fresh `caching_sha2_password` account timed out until a MySQL client had authenticated it and populated the server's authentication cache. CI verifies connections with that cache populated. The Hakana job builds the pinned checker on its first run and caches the binary. It also runs on pull requests.

Each runtime job assumes the repository's dedicated ECR pull role using GitHub OIDC. The repository variables `AWS_REGION` and `AWS_RUNTIME_PULL_ROLE_ARN` select the AWS region and role. The [role template](ci/ecr-role.yml) records the main-branch trust and the permissions for the shared runtime repository.

## Design references

The PHP source pinned in `laravel-parity.json` is authoritative for framework behavior and naming. The Go and Rust comparisons below describe feature coverage and do not define compatibility.

The feature comparison covers Laravel Go and Rust v0.2.0 and their application skeletons. Features from those projects with no `laravel/framework` counterpart live under `src/Laravel`: `Search`, `Feature` (feature flags), `Workflow` (with `Workflow\Testing`), `Inertia` (with `Inertia\Testing`), `Head`, `Slack`, `Tracing`, `Task`, and `Auth\Social`. Each folder takes its name from the Go package it follows. Hacklar exposes the features through Hack types, HHVM entry points, and explicit SQL migrations. [Laravel Go](https://github.com/laravel/go) · [Laravel Rust](https://github.com/laravel/rust)

| Area | Available in Hacklar | Where to exercise it |
| --- | --- | --- |
| Accounts and browser security | Session and bearer authentication, account recovery, email verification, OAuth with PKCE, CSRF, signed URLs, trusted proxies, authorization policies | [Account routes](example/accounts.hack) and [browser integration tests](tests/http_server.py) |
| Background work | Durable jobs, chains, batches, scheduled jobs and foreground tasks, workflow steps, timers, signals and replayable inboxes | [Console commands](example/commands.hack) and [worker tests](tests/inline_queue.hack) |
| Events and real-time updates | Typed listeners, after-commit dispatch, queued listeners, SSE, private and presence channels over the Pusher protocol | [Application runtime](example/runtime.hack) and [WebSocket integration](tests/pusher.mjs) |
| Application services | Cache, locks, feature flags, disks, outbound HTTP, search, mail, Slack, SMS, logs, and traces | [Services](src/services) and [search configuration](example/search.hack) |
| Database and frontend | SQLite and MySQL, typed queries and relations, keyset pagination, encrypted model fields, native XHP views, and React and Inertia with Vite and SSR | [Database integration](tests/integration.hack) and [Inertia integration](tests/client.hack) |

The MySQL driver follows HHVM's native async connection and query APIs. [HHVM asynchronous extensions](https://docs.hhvm.com/hack/asynchronous-operations/extensions/)

## Browser and background services

Run `make migrate` before starting the server or queue worker. The example serves an escaped HTML page at `/` alongside the JSON user endpoints. Set `EXAMPLE_PASSWORD_HASH` to a bcrypt digest to enable the example admin account. Over HTTPS, post a JSON password to `/login` with the header `X-Lara-Login: 1`. The response sets a secure, HTTP-only session cookie and returns the CSRF token. Send the cookie to `/me` to read the identity and include the token in `X-CSRF-Token` when posting to `/logout`. Each peer address has a sign-in bucket with capacity for fifteen attempts that refills steadily over five minutes. Behind a reverse proxy, set `TRUSTED_PROXIES` to the comma-separated addresses or CIDRs of the proxies you operate. The framework walks the forwarded address chain from the trusted peer. Configure the proxy to overwrite the inbound forwarded host and protocol with single values. By default the limiter uses the socket peer address.

Register a named route with `Router::named`. A path such as `/profiles/{name}` exposes the decoded segment through `Request::$parameters`. The route accepts its own middleware list. Use `Router::url` to generate a path with encoded segments. The request also exposes normalized headers, cookies and scalar query parameters.

The CLI accepts `announce MESSAGE [DELAY_SECONDS]` to enqueue an example job and `queue:work --once` to process one eligible job. Omit `--once` to poll. Invoke these commands through the same compiled HHVM entry point used by the Makefile's migrate target. Jobs have a 60-second lease and up to three attempts. Handlers must tolerate repeated delivery. Exhausted jobs stay in the database. The example handler dispatches a typed event, publishes an announcement, and caches its text for one hour. Authenticated browsers can subscribe with `new EventSource('/events')`. The endpoint returns up to 100 records at a time and resumes from the browser's last event ID on reconnect.

For local file storage, point `STORAGE_ROOT` at an existing application-owned directory. Run `storage:put KEY VALUE` or `storage:get KEY` through the CLI. Use `App\disk("public")` for the separate `FILESYSTEM_PUBLIC_ROOT` directory. To migrate between disks, set `FILESYSTEM_DISK=read-through`, `FILESYSTEM_PRIMARY` and `FILESYSTEM_FALLBACK` to distinct disk names. Reads promote missing objects with a conditional write, writes go to the primary, and deletes clear both. Set `FILESYSTEM_PROMOTION` to `best-effort`, `required` or `never`. Each local write publishes a temporary file with a same-directory rename. Keys can include nested directories. Each path segment must begin with a letter or digit and may contain letters, digits, dots, underscores and hyphens.

The session implementation draws on [Ted Huffman's authentication code](https://github.com/muglug/tedhuffman.com/blob/HEAD/src/Auth.hack), the page and mail layout structure draws on [mattbrown.dev's article renderer](https://github.com/muglug/mattbrown.dev/blob/HEAD/build/render.hack), and atomic file publication follows [We Are Multicolored](https://github.com/muglug/flags/blob/HEAD/app/flags.hack).

Register application CLI commands with `Console::command` in `App\commands`. The registry supplies help and checks positional argument counts. Run `schedule:run` from cron once a minute to evaluate the example hourly announcement. Use `Illuminate\Container\Container::bind` to construct a fresh service on each resolution, `singleton` to share one, or `instance` to install a prebuilt implementation. Scheduling runs on each invocation by default. Set `on_one_server` for callback schedules, or the final `oneServer` argument for queued schedules, to opt into a persistent interval claim. That claim advances in the same transaction that enqueues the job. A missed interval is skipped when the scheduler returns. Use `queue:failed` to list exhausted jobs after their lease expires and `queue:retry ID` to requeue one.

Pass a compiled command route file to `withCommands()` or the `commands` option in `withRouting()`. The file's callback receives the console registry and the service container after provider boot. The example registers `key:generate` in `example/routes/console.hack`.

`Testing\ConsoleCommand::run` executes the same command registry in process. Pass an argument vector and optional scripted input. The result captures stdout and stderr separately and supports exit-code and output assertions. Scripted secrets use HSL memory handles so tests can supply input without a terminal.

Use `ConsoleIO::deferred()` to queue in-process work or event dispatch from a command. The command drains those callbacks before returning its exit status.

The approval example registers a durable workflow. Run `workflow:start MESSAGE`, save the printed ID, and leave a queue worker running. Submit `workflow:signal ID DECISION` to resume approval. The worker replays the handler after suspension or restart. Named steps reuse their saved string result, timers preserve their original deadline, and a named signal keeps its first value. Perform database effects through the step's transaction. External effects require their own idempotency keys since an external service cannot participate in that transaction.

Form requests support JSON and URL-encoded or multipart form fields through `Request::input()`. `Validator::field()` accepts reusable rules and dotted paths, including list elements such as `items.*.name`. Call `validated()` to retrieve the values selected by those rules or `safe()` for a `ValidatedInput` with `only()`, `except()`, and typed input accessors. Both throw the accumulated validation errors. Form requests run `prepareForValidation()`, async `authorize()`, and validation before the route action. Override `getValidatedData()` for asynchronous checks such as database existence or uniqueness. Keep database constraints on values that must remain unique under concurrent writes.

Attach the `Illuminate\Foundation\Http\Middleware\HandlePrecognitiveRequests` handler to opt a route into validation previews. With `Precognition: true`, a preview runs the form's preparation, authorization, and validators and stops before the route action. An optional `Precognition-Validate-Only` header selects comma-separated fields such as `name,items.*.email`. A successful selection returns 204 with `Precognition-Success: true` before the form projects its typed result. Validation rules built through `getValidatorInstance()` use the selection, and configured post-validation callbacks run before success is signaled.

Add `Validator::bail()` to skip the remaining rules for a field after its first error. Set `stopOnFirstFailure()` before adding field checks to skip subsequent fields after an error. Form requests can override `validationData(Request $request)` and configure the request-local validator in `withValidator(Request $request, Validator $validator)`. Use `getValidatorInstance($request)` to build that validator in typed validation methods.

Use `Validator::after()` to register synchronous callbacks that can inspect `getData()` and `errors()`, and add messages with `add()`. Form requests can return these callbacks from `after(Request $request, Validator $validator)`. Explicit `passes()` and `fails()` rerun the callbacks using the eager rule results. `check()`, `errors()`, and the validated output accessors reuse the latest result.

Set a form request's `$redirect` and `$errorBag` for browser error feedback. The handler redirects and flashes the named errors through the active session middleware. JSON validation failures default to HTTP 422. `ValidationException::withMessages()` builds a failure from field messages and accepts a custom status.

Use `Request::old()` on the next request to refill a form after a validation redirect. The exception handler excludes password fields and uploads from old input. Use `dontFlash()` to exclude additional field paths. Application code can also explicitly store raw input with `flash()`, `flashOnly()`, or `flashExcept()`, and clear it with `flush()`.

Requests, `Fluent`, `ValidatedInput` and command input expose `boolean()`, `integer()`, `float()` and `clamp()` for dotted input paths. The scalar accessors accept typed defaults. Pass `true` as the third argument for strict validation. `clamp()` applies its bounds to the numeric input or fallback. `array()` and `collect()` return native Hack dicts for the input, a dotted path, or a vector of field paths.

Pass a Hack enum class pointer, such as `Priority::class`, to `enum()` or `enums()`. `enums()` retains the original keys when it skips invalid values. `str()` and `string()` return native Hack strings. Supply a value or a lazy callback as a default for `enum()`, `str()`, or `string()`.

Use `date()` to read a `DateTimeImmutable` with an optional parsing format and timezone. Blank or absent values return null. Invalid input raises `InvalidArgumentException`.

Use `Request::merge()` to normalize input with dotted paths, `mergeIfMissing()` to fill absent values, and `replace()` to replace the active input source. JSON normalization updates the decoded input while preserving the raw request body.

Use `Request::header()` for case-insensitive header names, `cookie()` for case-sensitive cookie names, and `bearerToken()` to read a bearer token. `hasHeader()` and `hasCookie()` also recognize values that are empty strings.

Use `Request::prefers()` to choose from offered MIME types. `accepts()`, `wantsJson()`, and `expectsJson()` expose the request's content preferences, including vendor JSON and AJAX requests.

Server responses support fluent `header()`, `withHeaders()`, and `withoutHeader()` methods. Use `header($name, $value, false)` to append a repeated header. The public `headers` dictionary exposes the primary value. Typed replacement and removal also clear appended values. `withCookie()` accepts the same serialized cookie as `cookie()`.

Use `Request::all()` to combine form or JSON input with uploaded files. Files fill blank fields and preserve nonempty values. Pass a list of dotted paths to select fields, or use `allFiles()` for the typed upload tree.

Use `inputValue($path, $default)` to read a single form, JSON, or query value. It follows dotted paths and supports `*`, `{first}`, `{last}`, and escaped markers. `has()` and `exists()` check exact top-level keys before following dots, including literal dotted keys and keys whose values are null. `only()` and `except()` select from the combined input and files. `filled()` checks the input bag and treats missing values, nulls, and whitespace-only strings as empty.

Gate callbacks and FormRequest authorization can return an `Illuminate\Auth\Access\Response`. Use `deny($message, $code)` to attach a reason or `denyAsNotFound()` to return a 404. A denied form request skips validation and the route action.

`Hacklar\Testing\Client::create` builds a fresh application against a migrated, private in-memory SQLite database. Feature tests can call `actingAs`, send JSON requests through the middleware and router, inspect the response, and assert persisted rows with `assertDatabaseHas`. The example in `tests/client.hack` exercises authenticated requests, database writes, and logout. Close the client's database in a finally block.

## Accounts and notifications

The browser session store keeps a hashed token, principal, CSRF token, and expiry. Migrating from the earlier cache-backed session implementation requires users to sign in again. The example admin password flow remains available.

To enable email registration or password recovery, run the SQL migrations and a queue worker. For local development, set `MAIL_MAILER=file` and `MAIL_DIRECTORY` to an existing private directory outside the web root. To deliver through Resend, set `MAIL_MAILER=resend`, `RESEND_API_KEY`, and `MAIL_FROM_ADDRESS`. Set `APP_URL` to the public HTTPS origin so email links reach the correct application.

Post JSON containing an email to `/account/verify/request` or `/account/reset/request` with `X-Lara-Login: 1`. Both return a generic 202 response. Follow the emailed link and enter the code and new password. Each code expires after thirty minutes, and issuing another code replaces it. Verification establishes the initial password. A successful reset revokes all sessions for the account. Sign in at `/login` with the same header and a JSON object containing `email` and `password`.

The CLI command `notify CHANNEL RECIPIENT SUBJECT TEXT` supports `mail`, `slack`, and `sms`. The Slack channel uses `SLACK_BOT_TOKEN`; its recipient is a channel ID or an incoming webhook URL. SMS uses `TELNYX_KEY` and `SMS_FROM`. Application code can inject an `HttpClient`; tests can use `Testing\FakeHttpClient` to inspect requests. Use `Gate<T>` to share a typed authorization policy across handlers.

## Browser assets and private channels

With Node 22.12 or later, run `npm ci` and `npm run build`. Start HHVM and open `/app` for the Inertia people directory. The adapter serves the initial HTML, shared props, partial reloads, version-change responses, and Vite's hashed assets. `npm run dev` starts Vite, recompiles Hack on changes, and runs the HTTP server and worker. Open `/app` on the Vite dev origin. For server-rendered pages, run `npm run build:ssr`, start `npm run ssr`, and set `INERTIA_SSR=1` on the HTTP server. The renderer binds to loopback. `INERTIA_SSR_PORT` and `INERTIA_SSR_URL` override the listener and the application's rendering endpoint. The adapter falls back to client hydration if the rendering service fails. Supply an XHP document factory as `InertiaOptions.root` to customize the shell. Per-page options include `ssr`, `encrypt_history`, and `preserve_big_integers`. Use `Inertia::flash`, `clearHistory`, and `preserveFragment` for visit state.

`Testing\Client::inertia($path)` reads an initial XHP-rendered page or an Inertia JSON reply. Assert the component, status, nested props, flash values, and deferred groups. `prop<T>` also checks a value's Hack type. Use `reloadOnly`, `reloadExcept`, and `loadDeferred` to drive additional visits on the same authenticated client.

Run `npm run broadcast` to serve WebSocket subscriptions. Reverse-proxy `/ws/` on the application origin to the gateway's loopback listener (default port 8081), preserving WebSocket upgrade headers. `APP_URL` supplies the allowed browser origin and `BROADCAST_APP_URL` identifies the internal HHVM server. Authenticated clients can connect to `/ws/announcements` or their own `/ws/user-<sha256(identity)>` channel. Each frame includes a string `id` and `message`. Pass the last received ID in `?after=ID` to resume. The gateway checks the session and channel policy on each poll and closes revoked subscriptions. `/events` continues to serve EventSource clients.

The database-backed `CacheLock` returns an owner-specific lease or null on contention. Release the lease in a finally block. The `feature:set NAME on|off [SCOPE]` and `feature:get NAME [SCOPE]` commands manage persistent global flags and per-scope overrides.

Social login supports GitHub, Google, Microsoft, and application-defined OAuth providers. Set a provider's `*_CLIENT_ID` and `*_CLIENT_SECRET`, configure its callback as `APP_URL/auth/<provider>/callback`, and open `/auth/<provider>` over HTTPS. The callback checks a browser-bound, single-use state and uses PKCE when exchanging the authorization code. The browser login page shows enabled providers. Applications can supply additional scopes and authorization parameters to `SocialLogin::redirect` and a `principal` callback for organization checks or local account lookup. By default the session identity uses the provider and its stable subject. Email-password accounts have separate identities. Run `auth:prune` to remove expired session and OAuth state rows.

An explicit `principal` callback can inspect `SocialProfile['verified_email']` when linking accounts. GitHub requires a granted email scope and a primary verified address. Google supplies addresses it can vouch for through Gmail or a Google Workspace domain. Applications can opt into `SocialEmailSource::MICROSOFT` to use email metadata from a validated Microsoft OpenID Connect exchange. In the example, set `MICROSOFT_VERIFIED_EMAIL=true` to enable that exchange and choose a tenant ID, `organizations`, `consumers`, or `common` through `MICROSOFT_TENANT`. For a work or school address, configure the Microsoft application's `xms_edov` claim. Custom providers can supply their own verification callback. Use `SocialLogin::providerPrincipal` to retain the original provider identity when the application has no matching local account. [Microsoft ID token claims](https://learn.microsoft.com/en-us/entra/identity-platform/id-token-claims-reference)

## Model search, record events and read replicas

Declare text columns in a table's `searchable` list in the model configuration and run `bin/models`. The generated query's `search($terms)` matches every whitespace-separated term against the selected columns. It binds the terms and treats LIKE wildcards as literal text. The people directory at `/app` uses this query by default. Search reads the same rows as the rest of the query, including pending changes inside a transaction.

Set `SEARCH_ENGINE=hybrid` to combine text and embedding results using weighted reciprocal ranks. Supply `text_weight`, `semantic_weight`, or `min_similarity` as search options.

To use an external directory index, set `SEARCH_ENGINE` to `meilisearch`, `typesense`, or `turbopuffer`. Configure the matching endpoint and credentials in [the search configuration](example/search.hack). Set `SEARCH_PREFIX` to isolate applications that share a backend. Run `search:import` to configure the index and load existing users. The directory indexes name and bio, then fetches matching SQL rows in search rank order. Record observers enqueue index updates for the worker. Set `SEARCH_QUEUE=0` to index after commit in the caller. Run the import after bulk SQL inserts or updates that bypass observers. For a clean rebuild after bulk deletions, run `search:flush` before `search:import`. Use `search:delete-index` to remove the configured directory index.

Set `SEARCH_RANKING=semantic` or `hybrid` to enable vector search on an external engine. For application-generated vectors, configure `SEARCH_EMBEDDING_DIMENSIONS`, `SEARCH_EMBEDDING_URL`, and `SEARCH_EMBEDDING_MODEL`, with `SEARCH_EMBEDDING_KEY` if the endpoint requires it. For provider-generated vectors, configure the embedder for Meilisearch, Typesense, or Turbopuffer in the search configuration. Rebuild the index before changing vector dimensions. Use `RemoteSearchIndex::raw` for provider response metadata and facets.

Declare typed remote attributes as filterable or sortable and index their values with `RemoteSearchIndex::putRecord`. Pass `SearchConstraints` to `search`, `raw`, or `simplePaginate`. The paginator hydrates hits in rank order and returns the page data and a `has_more` flag. Supported filters and sorting depend on the engine and ranking mode.

For semantic directory search, set `SEARCH_ENGINE=semantic`, `SEARCH_EMBEDDING_URL` to an OpenAI-compatible embeddings endpoint, and `SEARCH_EMBEDDING_MODEL` to its model name. Supply `SEARCH_EMBEDDING_KEY` when the endpoint requires authentication. Run migrations and `search:import` to populate the SQL vector store before querying it. The `discard` engine returns an empty result set.

The extension package retains the legacy `RecordRepository` service. Set `record_events` on a table to generate its typed records class, such as `UsersRecords`. This service's callbacks and automatic transactions are extension behavior. Attached models dispatch `saving`, `creating`, `created`, `updating`, `updated`, `saved`, `deleting`, `deleted` and `retrieved` through `fireModelEvent`.

Register named primary and replica connections with `Connections::add`. In the example, `DB_READ_HOSTS` takes a comma-separated list of MySQL replica hosts. For SQLite, `DB_READ_DATABASE` names a separately maintained read database. Model and report queries use the reader. Transactions and raw execute calls use the primary. After a write, the default connection reads from the primary for the rest of the request. Set `DB_STICKY=0` to keep using the replica outside transactions. Session and account checks always use the primary.

Use `Tasks::run($tasks, $limit)` for independent asynchronous operations within a request or worker. Pass a dictionary of closures that return awaitables. The concurrency limit applies when each closure starts, results keep their original keys, and the group waits for started work to settle before propagating an exception. Use `Tasks::first` to race tasks or `Tasks::timeout` to set a deadline. A task can pause through its `TaskContext` or check for cancellation before starting another operation. Use the persistent queue for work that must survive the request.

`Router::group` scopes a path prefix, route-name prefix, and middleware to a registration callback. Groups may nest. `Router::resource` registers typed index, create, store, show, edit, update, and destroy handlers for an explicit path. `Router::apiResource` defaults to index, store, show, update, and destroy. Use `only` and `except` for action selection, `names` for route names, and `parameters` to replace the default `id` parameter. PUT and PATCH share the named update route. For example, a group can expose the named route `v1.people.show`.

Set `CORS_ORIGINS` to a comma-separated list of exact trusted browser origins to enable credentialed cross-origin requests in the example. Applications can supply their own allowed origins, methods, and headers with `Application::withCors`. The policy handles preflight requests and adds CORS headers to eligible application error responses.

After migrating, run `db:seed` for all registered seeders, or `db:seed users` for the example people. The example reserves IDs 10001 through 10005 and skips existing IDs. Seeders share a transaction. `App\userFactory()` builds typed insert shapes with `make`, returns a derived factory with `state`, and persists rows with `create($transaction, $count, $first)`.

## Redis

Set `CACHE_STORE=redis` or `QUEUE_CONNECTION=redis` independently. Both default to the SQL database. Configure `REDIS_HOST`, `REDIS_PORT`, `REDIS_DB`, and an application-specific `REDIS_PREFIX`. Set `REDIS_PASSWORD` for authentication and optionally `REDIS_USERNAME` for ACL authentication. Use `Redis::request` for commands with array replies. `pipeline` sends a group over one connection and returns replies in command order. Set its transaction argument to true for MULTI/EXEC. Named connections are available through `App\redisConnections()`. Use `REDIS_URL` for an authenticated TCP or Unix socket connection, `REDIS_CACHE_URL` for a separate cache, or `REDIS_CLUSTER` and `REDIS_CACHE_CLUSTER` for comma-separated cluster seeds. Cluster transactions require a single hash slot. Use `publish` and `subscribe` for Pub/Sub and `dedicated` for blocking operations. Subscriber reconnection resumes future messages.

Use `rediss://` for verified Redis TLS. Install OpenSSL 3 on the application host. Each TLS connection opens an OpenSSL subprocess that verifies the peer hostname or IP against its certificate. To use a private certificate authority, set `ca_file` in the connection URL to the encoded absolute path of its CA file. Use matching TLS settings on cluster seeds so redirected connections can verify each node.

`App\cache($db)` returns the configured cache. Redis values preserve binary contents and expire on the server. Construct `new Illuminate\Cache\Lock(App\redis(), $name, $seconds)` for a Redis lock, then call `acquire`, `get` or `block`. The owner check and release run atomically. Workflow steps that write the example's SQL cache continue to participate in their SQL transaction.

Run migrations before starting a Redis worker. Direct dispatch goes to Redis. Jobs enqueued in SQL transactions enter the SQL outbox and a worker forwards committed rows. Both queue drivers support delays, leases, three delivery attempts, failed-job inspection, retries, and durable workflow resumption. Drain the old queue with its configured worker when changing drivers. Redis durability depends on the persistence and eviction settings of your Redis server.

Run `make test-redis` against a Redis test server. Each run generates its own key prefix. It checks authentication when configured, binary cache data, TTLs, stale lock owners, redelivery, failed jobs, and rollback of transactional dispatch.


## S3 object storage

Set `FILESYSTEM_DISK=s3` and `AWS_BUCKET`. S3, SQS, and SES use a shared AWS credential chain. It checks environment keys, profiles, profile credential processes, EKS web identity, ECS container credentials, and EC2 IMDSv2. Set `AWS_PROFILE` to select a profile. SSO and chained role profiles use the installed AWS CLI. The chain refreshes temporary credentials and resolves region from `AWS_REGION`, `AWS_DEFAULT_REGION`, or the selected profile. Presigned URLs expire by the credential's own deadline. To use an S3-compatible service, set `AWS_ENDPOINT` to its origin. The disk uses path-style bucket addressing and libcurl's AWS Signature Version 4 signer.

Use `storage:put KEY VALUE`, `storage:get KEY`, and `storage:delete KEY`, or resolve `StorageDisk` for binary-safe reads and writes. S3 keys may contain nested paths. Run `storage:stat KEY` for size, modification time, and content type. Use `storage:list [DIRECTORY] [--recursive]` to list keys. Use `storage:copy` or `storage:move` with source and destination keys. Select disks with `--from` and `--to`. Local copies publish atomically and same-disk S3 copies run on the storage server. Run `storage:write KEY [DISK]` to stream stdin and `storage:get KEY [DISK]` to stream to stdout. Use `storage:list --directories`, `storage:mkdir`, `storage:is-directory`, and `storage:rmdir` for directories. `StorageDisk::readStream` returns a caller-owned HSL handle. `writeStream` accepts a read handle and an optional size limit. Regular S3 uploads switch to multipart for larger objects. Encrypted storage retains the authenticated whole-object format. Tests can create a disposable `Testing\FakeDisk`. `StorageDisks::add` registers named lazy drivers and optional public mounts. Laravel Cloud can supply named disks and a default via `LARAVEL_CLOUD_DISK_CONFIG`. Use `storage:public-url KEY [DISK]` for a public URL and `storage:url KEY TTL [GET|PUT] --disk=DISK` for a disk-bound signed URL. The built-in public mount uses `FILESYSTEM_PUBLIC_MOUNT` and `FILESYSTEM_PUBLIC_ROOT`. S3 can use a public `AWS_URL` and virtual-hosted addressing. A missing object reads as null. Other service errors propagate to the caller. `make test-s3` exercises a uniquely named object in a preexisting test bucket with the configured credentials.

## Browser form feedback

The form at `/app` sends people to `POST /users`. Browsers and Inertia visits receive a 303 back to the directory. Invalid input returns field errors and the submitted ID, name, and email. API clients still receive a 422 JSON response. `BrowserForm` accepts an application-local return path and an explicit set of fields to restore. It stores feedback for five minutes behind a secure, HTTP-only cookie. The destination consumes it once, including across an Inertia version reload. Server-rendered handlers can call `pull` directly. `auth:prune` also removes expired form feedback.

## Creating and inspecting migrations

Run `bin/migration create_widgets` to create a timestamped Hack migration in `example/migrations`. Fill its statement vector with literal `Sql::raw` statements before running `make migrate`. The scaffold receives the SQL dialect for engine-specific statements. Its generated manifest registers each file in order at compile time. After merging migration files from another branch, run `bin/migration --refresh`. `bin/migration --check` detects a stale manifest. The CLI's `migrate:status` prints pending and applied IDs, including before the first migration.

## Application encryption

`key:generate` prints a fresh key for the configured `APP_CIPHER`. Store it as `APP_KEY`. Resolve `Encrypter` from application services for binary-safe encryption and authenticated decryption. The default is AES-256-CBC with HMAC-SHA256. AES-128-CBC, AES-128-GCM, and AES-256-GCM also support Laravel's ciphertext envelope. On rotation, list earlier keys in `APP_PREVIOUS_KEYS`, separated by commas. New writes use the current key. Keep the cipher the same while rotating keys.

Generated models can encrypt individual text columns. In the schema JSON, declare `"encrypted": {"contents": "string", "labels": "list", "metadata": "object"}`. Inserts, bulk inserts, upserts, and filtered updates encrypt values before writing. Row reads, projections, and plucks decrypt them. SQL NULL stays NULL. Size the physical column for the encoded ciphertext and backfill existing plaintext before enabling encryption. Use ordinary indexed columns for predicates, searches, and joins. After changing the current key, call the model's `rotateEncryption($db, ...$primaryKey)` for each row while the previous keys are configured. It locks the row and rewrites only values encrypted with an earlier key.

For stateless API access, run `token:issue PRINCIPAL TTL_SECONDS` and send the returned token in the Authorization bearer header to `/api/me`. Save the separate ID for `token:revoke ID`. The database stores a digest of the token. For expiring share links, set `APP_URL` to the public origin and configure `APP_KEY`. An authenticated GET to `/profile/share` issues a five-minute link. The recipient can open that link without a session. The signature covers the origin, path, expiration, and query parameters.


Set `FILESYSTEM_ENCRYPT=1` to encrypt objects on the configured local or S3 disk. Enable it on a disk containing encrypted objects or on a fresh disk. Existing plaintext objects need a separate migration.

## Request logs and traces

Set `LOG_REQUESTS=1` for structured HTTP logs, or set `OTEL_EXPORTER_OTLP_TRACES_ENDPOINT` to a collector's full OTLP/HTTP trace URL to enable logging and trace export. `LOG_LEVEL` sets the minimum severity, one of the PSR-3 levels from `debug` to `emergency`. Use `LOG_CHANNEL=stderr,daily` to write to multiple destinations. Supported channels include `stderr`, `stdout`, `daily`, and `laravel-cloud-socket`. Daily logs use UTC dates under `LOG_DIRECTORY`. Each channel can override `LOG_LEVEL` and `LOG_FORMAT`, for example `LOG_DAILY_LEVEL=warning` and `LOG_DAILY_FORMAT=text`. Command and job logs include the registered command or job name. Job logs also include the job ID. Set request-scoped logging fields with `$request->context->set($key, $value)`. Pass true as the third argument for hidden values. `once<T>` shares an asynchronous computation across callers in that scope. Use `JobQueue::contextual` and `pushContext` to pass visible and hidden values to a job. Only visible fields enter the request and job logs. An HTTP log includes the matched route template, method, status, duration, and request, trace, and span IDs.

Configure `OTEL_SERVICE_NAME` and a `TRACE_SAMPLE_RATE` from zero to one. Incoming W3C version-00 trace parents supply the trace ID and sampling decision. Handlers can use the request's logger and start child spans with `$request->span?->child(...)`. Finish custom spans in a finally block. `TracedHttpClient` propagates context to downstream services. `TracedExecutor` records database operations and preserves replica routing. The directory demonstrates both integrations when SSR is enabled.

## Browser session data

Attach `StartSession::handle` as route middleware to use `$request->session`. The directory uses it to show a confirmation on the first page after a successful browser submission. `flash` makes a value available for the next session-enabled request. `regenerate` rotates the cookie and CSRF token while retaining data. `migrate` rotates the cookie and preserves the token. `invalidate` rotates the cookie and clears the stored values.

Use `put` with a dictionary to apply several dotted values at once. `exists` includes keys whose value is null, while `has` and `hasAny` check for non-null values. `remember` runs its callback when the current value is missing or null. `flashInput` stores submitted values for the next request, where `getOldInput` reads a dotted value or the whole input.

`SESSION_DRIVER` defaults to `database` and also accepts `redis`, `file`, `array`, `cookie`, and `null`. Set `SESSION_TTL` in seconds (default 7200). Run migrations for the SQL store. Array sessions retain data for the lifetime of one application instance. The null driver discards it. Use `SessionManager::extend()` to register another `SessionStore` factory. A custom handler can implement `Hacklar\RequestAwareSessionStore` to return a request-bound instance.

After running the example migrations, set `SESSION_DATABASE_METADATA=true` to record `last_activity`, `user_id`, `ip_address`, and `user_agent` alongside database session values. A custom `SessionManager` can select a named database connection and table with `database_connection` and `database_table`. Enable the columns with `database_metadata` and supply `database_user_id` to resolve the application's typed user ID from the request. The default uses the authenticated request principal.

Set `SESSION_COOKIE` to customize the secure cookie name. `SESSION_SERIALIZATION` defaults to `php` and accepts `json` for JSON-encodable session values. Both serializers can read existing PHP and JSON sessions. Set `SESSION_ENCRYPT=true` to authenticate and encrypt stored values using `APP_KEY`. Keep earlier keys in `APP_PREVIOUS_KEYS` when rotating the encryption key. Enabling encryption starts a fresh session for anyone with previously unencrypted session data.

The cookie driver keeps the payload in a second cookie encrypted with `APP_KEY`. Reserve the `hacklar_session_` cookie prefix for this driver. The example skips a second encryption layer for those payload cookies when `ENCRYPT_COOKIES` is enabled. Cookie-backed payloads must fit in a 4 KiB cookie and remain valid until their authenticated expiration. Choose a server-side driver for blocking or revocation of stored session data.

The Redis session driver resolves the named `SESSION_REDIS_CONNECTION`, which defaults to `default`. For a custom cache-backed session driver, pass an `Illuminate\Contracts\Cache\Store` to `CacheBasedSessionHandler` and register its factory through `SessionManager::extend()`.

For `SESSION_DRIVER=file`, set `SESSION_DIRECTORY` to an existing readable and writable directory outside the public root. Restrict access to the application account or its trusted service group. Separate workers share the files and can reopen existing sessions. Call `FileSessionHandler::gc($lifetime)` from a scheduled task or opt into request-time collection with `SESSION_GC_CHANCES` and `SESSION_GC_OUT_OF`. The lottery applies to file, database and array sessions. The default zero chances leaves scheduled collection and backend TTLs in effect.

Set `SESSION_EXPIRE_ON_CLOSE=false` to keep the browser cookie for `SESSION_TTL` seconds. Configure scope with `SESSION_PATH` and `SESSION_DOMAIN`, and behavior with `SESSION_SECURE_COOKIE`, `SESSION_HTTP_ONLY`, `SESSION_SAME_SITE`, and `SESSION_PARTITIONED_COOKIE`. A blank SameSite setting omits the attribute. The default `__Host-` name requires HTTPS, the root path, and an empty domain.

Sessions save their request snapshot, so the last concurrent writer wins. Flash data ages when saving. `regenerate()` retains the old session by default, `regenerate(true)` destroys it, and `invalidate()` clears data and destroys the old session. The browser receives an opaque secure, HTTP-only cookie. Account authentication and password-reset revocation continue to use the SQL identity store.

Use `->block($lockSeconds, $waitSeconds)` on routes running `StartSession` as route middleware to serialize requests that carry the same session cookie. Set `SESSION_BLOCK=true` to apply blocking throughout the session middleware. The default lease and wait are both ten seconds. Override them with `SESSION_BLOCK_LOCK_SECONDS` and `SESSION_BLOCK_WAIT_SECONDS`. Choose a shared `SESSION_BLOCK_STORE` of `database` or `redis` across workers. When unset, it uses `CACHE_STORE`. Choose an explicit lock store when the cache uses failover. A zero wait makes one acquisition attempt. Exhausting the wait throws `Illuminate\Contracts\Cache\LockTimeoutException`. Set the lease long enough to cover the request, including its session write.

`StartSession` saves the previous URL and route name after a matched GET. AJAX and prefetch leave the previous navigation alone. Accepted precognitive requests skip session persistence. `Request::fullUrl()` preserves the original query spelling and order and uses a relative path when the request lacks a valid HTTP authority.

Construct `Redirector` with the current request to use `back()`, `guest()`, and `intended()`. Back navigation prefers a same-origin referrer, then session history. Redirects use local paths, with origin checks based on the effective request host and scheme. `guest()` saves an intended destination and `intended()` consumes it on the next redirect.

For in-memory sessions, pass an `Illuminate\Session\ArraySessionHandler` to `StartSession` and reuse that handler across requests. Pass `Illuminate\Session\NullSessionHandler` to keep session data only for the current request.

## Amazon SQS

Run migrations, set `QUEUE_CONNECTION=sqs`, and set `SQS_QUEUE_URL` to an existing queue. Configure `AWS_DEFAULT_REGION`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, and optionally `AWS_SESSION_TOKEN`. `AWS_ENDPOINT_URL_SQS` overrides the regional endpoint for SQS-compatible services. The worker signs requests with AWS Signature Version 4.

Direct jobs go to SQS. Transactional jobs and delays beyond SQS's per-message limit use the SQL outbox. FIFO queues use the configured `SQS_MESSAGE_GROUP` (default `default`) and stage delayed jobs until due. Set `SQS_VISIBILITY_TIMEOUT` to cover a handler's runtime. Failed handlers get three delivery attempts before the SQL failed-job list takes over. Use `queue:failed` and `queue:retry ID` on the same queue connection. Every workflow continuation keeps the same logical run ID.

Set `SQS_OVERFLOW_ENABLED=1` to keep oversized message bodies in a shared cache for fifteen days. `SQS_OVERFLOW_STORE` accepts `database` (default) or `redis`. Run `queue:prune-payloads` periodically to remove expired SQL overflow data. `make test-sqs` exercises the configured test queue, including failure and retry, and consumes its messages. Use a dedicated empty queue.

With `QUEUE_CONNECTION=cloud`, the application reads the connection and agent settings from `LARAVEL_CLOUD_MANAGED_QUEUES_CONFIG`. It signs SQS requests with the supplied credentials, resolves named queues, and inserts configured suffixes before `.fifo`. If the runtime agent is enabled, workers request messages and report results over its Unix socket. The event socket in `LARAVEL_CLOUD_LOG_SOCKET` receives queue activity and terminal failures. The worker sends the failed-job record before acknowledging the delivery. Use `queue:retry HTTPS_DASHBOARD_EXPORT_URL` to republish failed Hacklar jobs from an encrypted dashboard export. The export must belong to the configured queue, and `APP_KEY` or a previous key must decrypt it.

For local synchronous dispatch, set `QUEUE_CONNECTION=sync`. Ordinary jobs run before dispatch returns, including jobs dispatched with a delay. Jobs enqueued through a transaction run after commit and can start their own transaction. A rollback drops the callbacks. A workflow waiting for an external signal holds the synchronous caller open, so use a durable queue for interactive approvals. Set `QUEUE_CONNECTION=discard` to consume dispatches without running handlers or starting a worker.

Use `JobQueue::groups()->dispatch($mode, $entries)` to send a chain or batch of registered jobs. Each entry supplies a name and a payload. A chain releases its next job in the transaction that records the preceding completion. A batch makes all items eligible together. The CLI example `queue:group chain first second` prints an ID for `queue:progress ID` and `queue:cancel ID`. Progress records the number of completed items and items whose latest attempt failed. A successful retry clears that item's error. Cancellation skips pending work and lets handlers already running finish. Handlers still follow the queue's at-least-once delivery contract.

The example's HTTP and CLI entry points load `.env` from the project root. Copy `.env.example` for a local installation. Variables already set by the server or command shell take precedence, including empty values. Use single quotes for literals and double quotes for escapes and `${NAME}` expansion. File values are available to child processes. Read settings with `Environment::get`, `Environment::integer`, and `Environment::flag`.

Resolve `ProcessRunner` from application services to execute an argument vector. The result contains stdout, stderr, the exit code, and a timeout flag. Options include the working directory, environment overrides, stdin, a millisecond timeout, and an output callback. `Processes::start` returns a handle for signalling a running child and awaiting its result. `FakeProcesses` captures argument vectors and supplies test results without launching a child. The nonblocking pipe handling follows the [Ted Huffman image converter](https://github.com/muglug/tedhuffman.com/blob/HEAD/src/Support.hack).

Use `waitUntil($matches, $timeoutMs)` to wait for a process to report readiness. The predicate receives the stream and its captured output, including text written before you began waiting. Use `stop($graceMs)` to send TERM, give the process time to clean up, and escalate if it stays alive. The call returns the process result and its final output.

With a configured `APP_KEY`, enable `ENCRYPT_COOKIES=1` to encrypt browser cookies on the example's HTTP routes. The middleware authenticates each cookie name, accepts previous encryption keys, and drops invalid cookies on receipt. Existing plaintext cookies need to be reissued when enabling it. List names that must remain readable by the browser in `COOKIE_ENCRYPT_EXCEPT`. `Cookies::set` and `Cookies::forget` support secure, HTTP-only cookies with path, domain, SameSite, and expiry options.

Include `"remember": true` in the login JSON to receive a separate, revocable 400-day cookie. A subsequent GET or HEAD can restore an expired two-hour session and returns the current CSRF token in `X-CSRF-Token`. Concurrent restores use the same live session. Logout revokes that device's remembered login. Password reset revokes all sessions and remembered logins for the account.

Install reusable application packages in `App\packages()`. A package can register service bindings, routes, middleware, exception renderers, commands, jobs, scheduled tasks, migrations, seeders, and explicitly named resources. Package migrations and seeders have qualified names. The optional `check` callback validates configuration at registration. Packages can ship namespaced XHP components and expose individual `assets` with an explicit file and media type at `/vendor/<package>/<path>`. Service bindings from all packages are available before package routes register. The example account package supplies the account routes, queued mail handlers, and token commands.

Start application setup with `Application::configure($basePath)`. Register typed services, routes, and middleware on the builder and call `create()` to obtain the application. The optional second argument to `configure` supplies a custom exception `Handler`. It renders HTML for browser requests and JSON for API requests. In production, an unexpected exception produces a generic 500 and the logger records the error. Set `APP_DEBUG=true` locally to include the exception message. Register custom reporters with `reportUsing` and custom responses with `renderUsing`.

Pass provider classes to `withProviders(vec[ExampleProvider::class])`. Providers register services in `register()` and can use those services in `boot()`. The first HTTP request runs the `RegisterProviders` and `BootProviders` stages. Attach callbacks to those classes with `beforeBootstrapping()` and `afterBootstrapping()`. Calling `boot()` directly also initializes the configured providers.

Packages can declare a typed `providers` list and can exclude another package from discovery with `dont_discover`. Pass exclusions to `Packages::providerManifest()` or `Packages::web()` to control discovery for one application. Framework providers register first, followed by discovered package providers and then application providers. A provider implementing `Illuminate\Contracts\Support\DeferrableProvider` advertises typed service keys through `provides()` and registers when a listed service is resolved.

The compiled provider manifest stays in memory by default. Call `withProviderManifestCache('storage/cache/providers.json')` to reuse a JSON manifest across application starts. Use an existing writable directory. Relative paths resolve against the application base path. Changing the configured provider list or its order rebuilds the cache. Delete the file when a deployment changes a provider's deferred services or event triggers.

Register a lazy provider with `withDeferredProvider(ExampleProvider::class, vec[ExampleService::class])`. The application or its container activates the provider on first resolution of an advertised service without an existing instance. When the application has already booted, the provider boots during that resolution. `loadDeferredProviders()` activates the providers explicitly.

A deferrable provider can override `when()` to list event classes or interfaces that activate it. HTTP and Artisan dispatch use their application context. For standalone dispatch, call the typed dispatcher inside `$app->runWithEvents($callback)`. Triggers run in registration order, and listeners installed during activation start receiving events on the next dispatch. Use `$app->registered($callback)` to run a callback after configured provider registration.

Register a service factory with `scoped<T>()` to share its resolved value until `forgetScopedInstances()` is called. `scopedIf<T>()` leaves an existing binding in place. A long-running application can call the reset at a lifecycle boundary to rebuild scoped services while retaining ordinary singletons.

Use `resolving<T>()` and `afterResolving<T>()` to observe freshly built services that match a type. Each callback receives the service and its container. `resolvingAny()` and `afterResolvingAny()` apply to all freshly built services and run before the typed callbacks in their respective phases.

Use `beforeResolving<T>()` to observe lookups for a specific typed key, including cached services. The callback receives the requested classname and the container, so it can supply a binding before lookup. `beforeResolvingAny()` runs for every key before the matching typed hooks.

Use `rebinding<T>()` to observe replacements for a typed key. It returns the current service when the key is bound. `refresh<T>()` accepts a typed assignment callable and invokes it on later replacements.

Use `$services->when<Report>()->needs<Storage>()->give($container ==> new ReportStorage())` to select a dependency while the `Report` factory is running. `giveService<ReportStorage>()` resolves that implementation through its own binding. Contextual selections run the dependency's decorators and resolution hooks. They bypass the default instance cache, and nested factories get their own context. Configure aliases before declaring contextual bindings that use them.

Use `extend<T>()` to decorate services before resolution callbacks run. A registered decorator applies to later factory builds. Extending an already cached service applies the new decorator immediately and notifies rebound listeners. `forgetExtenders<T>()` clears the decorators for future builds.

Use `alias<TTarget, TAlias>()` to expose a service through a supertype. Lookups share the target’s resolution, cache, decorators, and rebound listeners. An explicit binding or instance can replace the alias.

To configure encryption through the application, bind `Hacklar\EncryptionConfig` in `withServices()` and register `Illuminate\Encryption\EncryptionServiceProvider`. Use `EncryptionConfig::fromEnvironment()` to read app keys from the environment. The provider resolves the concrete encrypter and both encryption contracts to the same instance.

Use `withMiddlewareConfiguration()` to prepend, append, replace or remove global middleware. Pass the original middleware when replacing or removing an entry. Use `withMiddleware()` to add one middleware directly.

Implement `Hacklar\TerminableMiddleware` when middleware needs to run after the response is sent. The kernel calls `terminate($request, $response)` on the selected route middleware first and then on the global stack. Both phases use the same middleware instances and request context.

The public entry point uses `Application::handleRequest()` to handle the request, send the response, and drain deferred work through the bound HTTP kernel. Application code can bind a typed `Illuminate\Contracts\Http\Kernel` to customize that lifecycle.

Register route middleware names with `alias()` and `group()` in `withMiddlewareConfiguration()`. Add `Hacklar\MiddlewareReference::alias('name')` or `::group('name')` to a route’s `middleware()` list. Groups can contain callables and other named groups.

Use `groupWith(shape(...), $register)` to share path and name prefixes, middleware, a typed controller adapter, a domain, `where` predicates, or metadata. Nested groups append prefixes and middleware, replace the domain or predicates they specify, and recursively merge metadata dictionaries. Metadata lists replace the outer list. Domain groups accept DNS patterns such as `{tenant:slug}.example.com`. Host parameters are available before path parameters, and host-specific routes take precedence over general routes. Signed named URLs use the group domain and require the same host when verified.

Pass a compiled route-file function to `withRouting(null, shape('web' => App\Routes\web<>))`. The configuration also accepts `api` loaders, an `api_prefix` override, and a `then` callback. API and web files load after providers boot. Early route listing and signed URL generation load pending files as needed.

Set the `health` option in `withRouting()` to register a health endpoint. Listeners on `HttpLifecycleEvents::diagnostics` receive `DiagnosingHealth` on each check. A diagnostic exception produces HTTP 500 and is reported through the application's exception handler. The health path stays accessible during maintenance configured with `withMaintenance()`.

Use `await $app->maintenanceMode()->activate(shape(...))` or `await $app->maintenanceMode()->deactivate()` to change the application's maintenance state. The default driver keeps state in memory. Pass `new FileBasedMaintenanceMode($directory)` to `withMaintenanceMode()` to write `down` atomically in an existing directory, or pass `new CacheBasedMaintenanceMode($store)` to share state through a cache store. The cache driver uses `illuminate:foundation:down` by default. Workers can poll the same state with a callback that returns `$app->isDownForMaintenance()`.

Paths and `*` patterns configured in the builder or stored with the payload stay available. A maintenance payload can set a status, retry and refresh headers, a local redirect, a pre-rendered HTML template, and a secret path that issues an expiring `laravel_maintenance` bypass cookie. Configured health routes stay available with either maintenance API.

The default Foundation Artisan console provides `down` and `up`. Configure a file or cache driver to carry state between CLI and HTTP processes. `down` accepts `--retry`, `--refresh`, `--redirect`, `--status`, `--secret`, and `--with-secret`. Register a `Hacklar\MaintenanceModeView` service to resolve `--render=VIEW` to HTML. The commands dispatch `MaintenanceModeEnabled` and `MaintenanceModeDisabled` through the application's `Hacklar\MaintenanceModeEvents` dispatcher after the state change.

Use `priority()` in the middleware configuration to order route middleware across groups and individual routes. `prependToPriorityList()` and `appendToPriorityList()` position entries relative to existing priorities. The router orders the resolved callables after applying route exclusions.

Use `singleton()` for a named resource with one instance per URL. It registers show, edit and update. `apiSingleton()` selects show and update by default. Set `creatable` to add creation and deletion actions, or set `destroyable` to add deletion. The API variant skips the HTML creation route. Pass `null` as the path to infer it from a resource name such as `media/accounts.photo`. Supply `dict['accounts' => 'account']` in the `parameters` option to produce `/media/accounts/{account}/photo` and a route named `accounts.photo.show`.

`resource()` and `apiResource()` accept the same inferred path format. Their collection routes use the base path and their member routes append an `id` placeholder. Set the leaf resource's entry in `parameters` to choose a different member placeholder.

`resources()`, `apiResources()`, `singletons()`, and `apiSingletons()` register several resources with shared options. Pass a dict keyed by resource name. Values can be typed controller adapters or action shapes, and each resource derives its path from its name.

Use `pendingResource()`, `pendingApiResource()`, `pendingSingleton()`, or `pendingApiSingleton()` to configure routes before publishing them. Chain action selection, route names, parameter names, middleware, exclusions, and `where()` predicates, then call `register()` to receive the routes. Pending registration retains the group where it was created. Repeated calls return the same routes, and a failed route load can be retried.

Register a resource controller with `Hacklar\ResourceController::forType<TController>()`. Pass the application container and typed adapters keyed by `Hacklar\ResourceAction`. An adapter receives the resolved controller and the request, so it can pass bound models to a typed controller method. Register the controller's constructor dependencies through the container. The controller is resolved when its action runs. Optional per-action controller middleware uses the same aliases, groups, exclusions, and priority as route middleware. `route:list` includes the controller's `Class@action` for controller routes.

Use `Hacklar\ControllerActions::forType<TController>()` to define named adapters for ordinary routes. Pass the adapters to `$router->controller($actions, $register)`. Within the callback, `get()`, `match()`, `addRoute()`, and `named()` can reference a registered action by name. Controller groups compose with route groups, and closures inside them remain ordinary handlers.

For a single-action controller, implement `Hacklar\InvokableController::invoke(Request)` and pass `RouteAction::makeInvokable<TController>($container)` as the route handler. Hacklar resolves the controller from the container after middleware and route binding. Route listings use Laravel's `Class@__invoke` action name. Use `makeInvokableWithMiddleware<TController>()` for controllers that also implement `HasMiddleware`.

A controller can implement `Illuminate\Routing\Controllers\HasMiddleware` to declare middleware statically. Use `forTypeWithMiddleware<TController>()` on `ControllerActions` or `ResourceController` to check the declaration at registration. Return middleware callables, named references, or `Controllers\Middleware` entries filtered by `only()` and `except()`. Laravel-style action filters apply before alias resolution.

For an inferred nested collection resource, `shallow()` keeps collection actions beneath the parent and moves show, edit, update, and destroy to the leaf resource path. The enclosing group and slash prefixes still apply. For example, `teams.members` can keep `teams.members.index` and expose `members.show` at `/members/{id}`. Set `shallow` to `true` in the immediate registration options for the same behavior.

Use `bindModels()` on a route or pending resource to associate URL parameters with typed `Hacklar\RouteModelBinding` callbacks. Use `forModel<User>()` for a standalone lookup and `forChild<User, Post>()` to supply both a standalone lookup and one that receives the resolved parent. Declare a custom key with `{post:slug}` or a final optional key with `{post:slug?}`. Route listings and named URLs use the parameter name `post`. You can also configure custom fields through `setBindingFields()` on a route or `scoped()` on a pending resource. The callbacks receive the decoded URL value and optional field name.

A child with a configured field resolves through the immediately preceding bound parent. `scopeBindings()` also enforces the parent lookup for default fields. `withoutScopedBindings()` selects standalone lookups, as do shallow member routes that have no parent placeholder. A scoped lookup requires a child callback. The matched route exposes the resolved values through `parameter()` and preserves decoded URL values through `originalParameter()`. A missing lookup produces a 404 unless `missing()` supplies a response. On a pending resource, that handler applies to show, edit, update, and destroy actions.

Routes and pending registrations offer `whereAlpha()`, `whereAlphaNumeric()`, `whereNumber()`, `whereUuid()`, `whereUlid()`, and `whereIn()`. `whereIn()` checks the supplied scalar or enum values literally. Use `where()` with typed predicates for other checks.

Subscribe through the console application's `events()` dispatcher to receive `CommandStarting` and `CommandFinished` for registered commands. Both carry the command name, original arguments and configured output. Completion reports the exit status after deferred output drains.

Register interval and calendar jobs with `SchedulePlan::every` and `SchedulePlan::cron`. A five-field expression accepts lists, ranges, steps, and weekday and month names. Supply an IANA time zone and an optional predicate. Run `schedule:list` to inspect the plan and `schedule:run` to run due tasks. Register foreground callbacks with `call`, console commands with `command`, and external argument vectors with `program`. They run in registration order and accept an interval in seconds or a cron expression. Set `overlap_ttl` to a lease longer than the maximum task duration.

Use `before`, `after`, `after_result`, `on_success`, and `on_failure` hooks for individual tasks. Subscribe through `SchedulePlan::events()` for lifecycle notifications across the plan. `tickReport` collects task outcomes, elapsed times, process output, and failures while continuing through the remaining due tasks. `schedule:run` exits with status 1 when a task or hook fails.

Set `SCHEDULE_CONCURRENT=true` to start independent due tasks concurrently. A task marked `blocking` finishes before later registrations start. Reports retain the schedule's registration order.

Pass an idempotency key to `workflow:start MESSAGE [IDEMPOTENCY_KEY]` to get the same run ID after a repeated start. Run creation and queue dispatch commit together. Inspect progress with `workflow:show ID` or `workflow:list [LIMIT]`. `workflow:cancel ID` stops a queued or waiting run. A running handler observes cancellation at its next checkpoint. Runs created before the workflow registry migration can finish through the queue, but have no historical status record.

Use `workflow:start MESSAGE --unique=KEY` or `JobQueue::startUnique` to share a run while it remains active. The key is freed when the run completes, fails, or is cancelled. The API returns the run ID and an `existing` flag. Unique keys are shared by the queues using the same workflow database.


## Uploads, metadata, feature values and cache operations

Authenticated clients can post the multipart field `document` to `/uploads` with their session and CSRF token. The example accepts text, PNG, JPEG and WebP up to 2 MiB. It checks the temporary file, detects the content type, validates image dimensions and stores the file under a random key on the configured disk. Nested upload fields are available through the request file collection. The upload checks and the home page's HTML metadata follow patterns from [Ted Huffman's site](https://github.com/muglug/tedhuffman.com).

Use `Head` with `View::page` to render page titles, canonical URLs, social previews and JSON-LD. Scoped feature flags can store JSON values and register resolvers. Use `feature:value` to inspect a value and `feature:forget` to clear a stored decision. `Lottery` supports fractional odds and an injectable draw for deterministic tests.

SQL and Redis caches support read-through with `remember`, add-if-absent with `add`, atomic retrieval and deletion with `pull`, and signed counter updates with `increment`. A counter keeps its original expiration across increments. A separate worker can restore a lease using its owner token and renew it with `refresh`.

Set `BCRYPT_ROUNDS` to configure password hashing cost (default 12). A successful password login upgrades a digest with an outdated cost. Signed-in email accounts can post `current_password` and `password` to `/account/password` with their session and CSRF token. A successful change rotates the session.

## Maintenance mode

Run `down [RETRY_SECONDS]` to return HTTP 503 before opening the database. When supplied, a positive interval sets the Retry-After header. Queue workers pause between jobs and scheduled dispatch pauses until `up` restores service. Both commands work during a database outage. Set `MAINTENANCE_DIRECTORY` to an existing private directory writable by the operator and readable by all serving and worker processes. The example defaults to its application directory.


Use `notify:queue CHANNEL RECIPIENT SUBJECT TEXT` to deliver a mail, Slack or SMS message through the worker. Applications can register their own channel factories on `Notifications` and enqueue messages inside a transaction. An `Events<T>` dispatcher can register a durable listener with `listenQueued`, a stable job name and an event encoder and decoder. Use `listenAtDispatch` for transaction-aware listeners and `listenAfterCommit` for listeners that need committed rows. A queued listener can supply a predicate, middleware, and a debounce key. `background` schedules an event on the request’s deferred work list. Tests can record all or selected dispatches with `Testing\FakeEvents`. Register the listener on both the sending and worker processes. Pass the transaction to `dispatch` to roll back queued listeners with the triggering write, or use `afterCommit` to delay all listeners until commit.

Use `Notifications::sendTo` with a `NotificationPlan<T>` to select routes and render messages for each recipient. Missing routes are skipped. Mail can include HTML and stored attachments. `enqueueTo` stages each recipient and channel as a separate job inside the caller's transaction. Its queue selector can send channels to different lanes, so a retry on one channel leaves other deliveries independent.


For asynchronous policies, define an `Ability<TUser, TResource>`. Its callback receives the user (null for a guest) and the resource, and returns either null to allow the action or an `HttpError` with a public denial status and message. An optional before callback can grant or deny an operation before the policy queries the database. Use `allows` for a boolean decision in a view and `authorize` to enforce the decision in a handler.


Workflow inboxes accept multiple ordered messages, including messages that arrive before a worker reaches its wait. Use `workflow:deliver ID INBOX MESSAGE_ID CONTENTS` and read with `$flow->inbox($name)->next()`, retaining the inbox object between reads. Reusing a message ID with the same contents is idempotent. Each replay starts at the first message. `nextWithin($seconds)` returns null when the deadline passes and records that outcome for replay. A later read can still consume the message. For an external one-shot callback, generate a time-limited link with `workflow:resume-url ID SIGNAL TTL_SECONDS` and POST JSON containing a string `value`. The signature binds the run and signal. Treat the URL as a bearer credential. The first accepted value wins across retries.

Use a named token to resume a workflow by an application identifier such as `expenses.42.decision`. At most one active run in the workflow database owns a token. Pass the token in the `tokens` argument to `JobQueue::startWorkflow` to accept messages before the handler reaches its wait. `Workflow::waitForToken` reads the first value. `Workflow::tokenInbox($token)` provides ordered `next()` and `nextWithin()` reads. Use `waitForTokenWithin` for a one-shot deadline based on when the value reaches the store. Successful reads and timeouts replay on retry. An unpurged failed run keeps its values and can reclaim the token on a later wait. Completed and cancelled runs release their tokens and discard buffered values.

Try `workflow:start-token TOKEN MESSAGE` followed by `workflow:resume-token TOKEN VALUE [MESSAGE_ID]`. The resume result reports `queued`, `due`, or `not_found`. Supply a message ID when retrying the same delivery. `workflow:waiting-token TOKEN` returns the current waiting run ID or `null`. Applications can call `JobQueue::resumeWorkflow` and `waitingWorkflow` directly. Pass an open transaction on the workflow database to start or resume work as part of the same commit. Use `Workflow::resumeToken($name)` to derive a stable token scoped to a run.

Authorize callers before accepting a named token. `workflow:token-url TOKEN VALUE TTL_SECONDS` creates a signed callback bound to the current run and the exact response. POST JSON with the matching string `value`. Repeating a callback with the same signature records one delivery, and a callback issued to an earlier owner cannot resume a run that later claims the same name.

Use `workflow:webhook-url TOKEN TTL_SECONDS` when an external service supplies the response. POST a JSON document of up to 1 MiB. A request with a valid signature delivers the original JSON to the run named by the URL and returns 202. A malformed document returns 400. Build the same callback from a running workflow with `WorkflowWebhook::url`, passing the run ID, token, and absolute expiry. Treat the signed URL as a bearer credential. Each successful POST appends one message.

Use `TypedWorkflowToken<Decision>` when the workflow and its producer share a Hack payload type. Claim the token by passing its `name()` in the start options. Call `resume($queue, $decision)` to deliver a value and `waitForTypedToken` or `typedTokenInbox` to receive it. A timed typed wait returns `null` on timeout or a shape with a `value` field for a delivered payload, including a nullable value. Types must be runtime-enforceable and round-trip through JSON.

### Workflow database

The default `WORKFLOW_STORE=database` commits workflow state and queued advances on the application's database connection. To give workflow state its own database, configure the same store on web and CLI processes and queue workers using that store.

```dotenv
WORKFLOW_STORE=sql
WORKFLOW_STORE_NAME=reviews
DB_WORKFLOW_CONNECTION=sqlite
DB_WORKFLOW_DATABASE=example/workflows.sqlite
```

Use a separate MySQL schema with `DB_WORKFLOW_CONNECTION=mysql`. Set `DB_WORKFLOW_HOST`, `DB_WORKFLOW_PORT`, `DB_WORKFLOW_USERNAME`, and `DB_WORKFLOW_PASSWORD` when the workflow connection differs from the application's. Run `make migrate` to install migration 049 on the application database and the workflow schema on the selected database. Use distinct worker lanes when different stores share a Redis or SQS deployment.

A start, retry, or wake commits its delivery intent with workflow state. A worker relays the intent to its queue and records a receipt with the delivery so a retry after an interrupted handoff reuses that delivery. `workflow:recover` can create a fresh delivery when the original was lost after handoff. Pruning clears workflow history and pending intents. Workers discard any previously published delivery for the retired run.

`JobQueue::withWorkflowStore($db, $name)` also accepts an already-open workflow database. Tests can pass one migrated SQLite `:memory:` connection to all local workflow clients. Transactions supplied to workflow starts and resumes must come from the configured workflow database. `Workflow::step` and `retryStep` use that database for SQL writes and their checkpoints. Use `externalStep` with its stable idempotency key to coordinate writes to another service or database. Send ordinary jobs and workflow starts in separate batches when they use separate databases.

### Custom workflow drivers

Implement `Hacklar\WorkflowDriver` to store workflow runs, leases, checkpoints, tokens, and pending advances in your own backend. Attach the instance to a queue with `JobQueue::withWorkflowDriver($driver, $name)`. A package can register it through `QueueConnections::addWorkflowDriver($name, $driver)` in `queue_connections` and select it with `WORKFLOW_STORE=<name>`. Producers and workers use the same name and backing store.

`MemoryWorkflowDriver` stores all workflow state in the process. Share one instance between local producers and workers. A worker-backed queue delivers the advances, with the same receipt handling as the separate SQL store. Use a persistent driver when producers and workers run in different processes.

Use `Workflow::valueStep` for a replayable callback that returns a string, and `retryValueStep` for a value step with a retry budget. `externalStep` passes a stable idempotency key to its callback. Portable handlers also support timers, parallel work, attributes, signals, and ordered token inboxes. Use a SQL workflow store for callbacks that need a SQL transaction to commit application writes with a checkpoint. Dispatch non-SQL workflows directly through the worker queue.

`Testing\WorkflowRun::start($name, $payload, $register)` registers a handler on an isolated memory driver and advances it until it suspends or settles. Use `await using` for the run handle. Call `travel($seconds)` to change its frozen clock and `advance()` to run the next due turn. `resume($token, $value)` delivers a value to the test run and advances it when ready. Use `assertStatus`, `assertOutput`, `assertWaitingFor`, or `snapshot()` to inspect the result. The helper needs no migrations or worker.

Pass `shape('steps' => dict['charge' => 'fixture receipt'])` to replace named portable step results. A stub records zero attempts. Use `assertStepRan`, `assertStepNotRan`, `assertStepTries`, and `assertRetrying` to check execution and retries. `steps()` returns step results and errors for the run.

Attach `Testing\FakeWorkflows` to a queue to capture workflow starts from your application. Committed starts are available through `starts`, `assertStarted`, and `assertStartedTimes`. Use its `only` and `except` filters to let selected workflows use their configured stores during the test.


Mail supports HTML and plain text alternatives, multiple To, Cc, Bcc and Reply-To addresses, and binary attachments with optional inline content IDs. Pass a typed `MailMessage` to `MessageMailer::deliver`. Select `MAIL_MAILER=ses` for AWS SES v2 with `AWS_DEFAULT_REGION`, AWS credentials and `MAIL_FROM_ADDRESS`. Use a comma-separated list such as `resend,ses` for ordered failover. A transport timeout after the provider accepted a message can result in duplicate delivery. Tests can inject `FakeMailer` to inspect notifications without delivering mail.

Use `MailDelivery::send` to send a message with attachments from named disks. Use `enqueue` with a queue and an executor to schedule the same message. A transactional enqueue rolls back with the caller, and workers open stored attachments when they deliver the job. Constructor records for stored attachments take a key and optional disk, name, type, and content ID. For the application mail service, use `Testing\Client::fakeMailer` to capture deliveries.

Configure `APP_KEY` on producers and workers for queued mail and notifications. Their payloads, including email-change confirmation links, are authenticated and encrypted. Workers use `APP_PREVIOUS_KEYS` for queued messages produced before a key rotation and can read legacy plaintext jobs during rollout. A queued SMS carries a stable Telnyx idempotency key across attempts. [Telnyx messaging API](https://developers.telnyx.com/api-reference/messages/send-a-message)

`MailMessage` can specify a sender, custom headers, and tags. Queued messages retain those fields. Resend accepts a `resend_template` with a hosted template ID and typed variables. Select the Resend transport for those messages.


`Validation::field` accepts dot paths, numeric list positions and wildcards over lists or dictionaries. Built-in rules include required and nullable values, choices, numeric ranges, list length and uniqueness, patterns, calendar dates, and accepted checkboxes. Use `sometimes` for conditional validation and `same` to compare top-level fields.

Use `Request::prefers` to choose between offered media types using the Accept header. `Response::stream` accepts a chunk producer. `Response::file` streams files and supports a download filename. The Vite asset handler uses it to serve compiled browser bundles.


Workers support `queue:pause`, `queue:resume`, and `queue:restart` through the shared database. Restart asks long-running workers to exit after their current job. A process supervisor can then start workers running the new application version. `queue:work --stop-when-empty` drains available work, and `--max-jobs=N` exits after N deliveries. Use `--stop-when-empty-for=SECONDS` to exit on an idle poll after that interval has elapsed since the last completed delivery or worker start. Job registration accepts ordered middleware that can call the next handler or throw `ReleaseJob` with a delay. Register a queue observer to receive started, released, completed, cancelled and failed attempt events.

CLI packages can resolve `Hacklar\WorkerEvents` to listen for worker startup, idle polling, lane pause and resume, and shutdown. `WorkerStopping` includes the reason, exit status, delivery count and last delivery time.

Resolve `Illuminate\Queue\QueueManager` to pause a lane permanently with `pause()` or temporarily with `pauseFor()`. `getPausedQueues()` filters the supplied lanes in order. Use `pauseAll()` and `resumeAll()` to change the global pause, while individual pauses keep their own state. The commands accept a `connection:queue` argument, the existing queue and connection flags, or `--all`. With no arguments they still change the global pause. Listen to changes through `Hacklar\QueuePauseEvents`. Workers running code from before timed pauses need an upgrade to see those pauses.

Resolve the bus dispatcher from the application container. Pass an async callable to `dispatchNow()` to keep its result type, or pass a named payload from `TypedJob::command()` to `dispatchToQueue()` for a delivery ID. `dispatchSync()` runs a queued command through the existing job middleware and accepts an optional transaction.

The concrete dispatcher accepts mixed direct and queued commands in `bulk()`. It runs the direct commands in input order, then sends queued entries in batches by connection and queue. Each queued command keeps its payload and delay.

Use `dispatchAfterResponse()` to run a callable or queued command synchronously during termination. HTTP requests run these callbacks after the response is sent and application termination callbacks finish. Artisan drains them with the command's deferred work. The dispatcher reports failures and continues with subsequent commands. Outside a request or command, or when `withoutDispatchingAfterResponses()` is set, it runs the command immediately.

The worker dispatches typed queue delivery events through `Hacklar\WorkerEvents`. An idle poll emits `JobPopping`. A claimed delivery can emit processing, release, failure, and attempt events as it settles. Each event identifies the connection, and delivery events carry the job ID, registered name, queue, and attempt count. Pass the worker event dispatcher to `JobQueue::workOne()` to observe a standalone poll.

Resolve `Hacklar\WorkerEvents` from the application to observe synchronous jobs as well. The sync connection and queued commands run by `dispatchSync()` or `dispatchAfterResponse()` emit processing, outcome, and attempt events without polling. A job enqueued on the sync connection inside a transaction emits its events when it runs after commit. Standalone queues can share the dispatcher with `withDeliveryEvents()`.

Durable job dispatch emits `JobQueueing` before the storage or transport attempt and `JobQueued` after acceptance. A transactional SQL or outbox enqueue emits `JobQueued` when the outer transaction commits. Both events expose the job name, delay, and original payload. The `payload()` accessor decodes JSON and returns the original bytes for opaque payloads.


Set `CACHE_STORE=failover` to try Redis first and SQL when an operation raises an exception. A healthy store's miss is returned directly. Use one shared backend when all clients must agree on a counter or lock during outages. `$cache->memo()` shares in-flight reads, including misses, for the lifetime of the memoized instance. Writes through that instance invalidate its local result. `FlexibleCache::remember` serves a fresh value, returns stale data while scheduling a refresh on `$request->deferred`, or rebuilds synchronously after expiry.


`JobQueue::debounce` accepts the triggering transaction, job name, grouping key, payload, quiet interval and an optional maximum wait. Workers discard superseded deliveries. The synchronous connection executes each delivery after commit. Set `SEARCH_DEBOUNCE_SECONDS` to coalesce repeated directory updates for one user.


## Reverb and Pusher-compatible broadcasting

For local development, set `REVERB_APP_ID`, `REVERB_APP_KEY`, and `REVERB_APP_SECRET` in `.env` and run `reverb:start` through Artisan or `npm run reverb`. The bundled server uses Node and listens on `127.0.0.1:6001`. It handles public, private, presence, and cache channels, and relays client whispers among subscribed private or presence members. Use `--host`, `--port`, `--path`, or `--debug` for local overrides. `REVERB_APP_ALLOWED_ORIGINS` restricts the browser origins that can connect. `REVERB_APP_ACCEPT_CLIENT_EVENTS_FROM=none` disables whispers. The bundled server keeps connection state in one process. For a separate compatible server, `make realtime` starts Soketi using Docker Compose.

The local server accepts signed Pusher HTTP API requests for publication, channel and cache details, presence rosters, and connection counts. The signed user termination endpoint closes all matching connections within the selected application. [Pusher HTTP API reference](https://pusher.com/docs/channels/library_auth_reference/rest-api/)

Set `BROADCAST_CONNECTION=reverb`, `REVERB_URL` (the server's HTTP origin), `REVERB_APP_ID`, `REVERB_APP_KEY` and `REVERB_APP_SECRET` to send the announcement job to a Reverb or Pusher-compatible server. Its browser WebSocket endpoint and public app key belong in the Echo client configuration. Configure Echo's channel authorization endpoint as `/broadcasting/auth` and send the logged-in session's `X-CSRF-Token`. The endpoint signs private and presence subscriptions for the authenticated principal. Presence membership uses an opaque principal hash.

Announcements use event name `Announcement` on `private-announcements` and `presence-announcements`. Set `VITE_REVERB_APP_KEY`, `VITE_REVERB_HOST`, `VITE_REVERB_PORT`, and `VITE_REVERB_SCHEME` when building the live Inertia example. Sign in before opening the directory to authorize its private channel. `InertiaProp` accepts a `live` option with channel listeners, event names, and an optional throttle. A broadcast with `__inertia.props` updates the affected props directly. An event without that data triggers a partial reload. The client releases private subscriptions when the page changes. For an individual event, use `broadcast:send CHANNEL EVENT JSON [EXCLUDE_SOCKET]`. The server signs the body and can exclude the originating socket. Run `node tests/pusher.mjs` with `TEST_APP_URL`, `TEST_PUSHER_WS_URL` and `TEST_LOGIN_PASSWORD` against a migrated example and a compatible server configured with the same app credentials. The test authorizes two subscriptions and checks a delivered event.

Resolve `EventBroadcasts` to attach broadcasts to typed events with `listen` or dispatch a one-off message with `send`. Messages carry channel names, an event name, and a payload. `send` queues delivery, and `sendNow` publishes directly. Both wait for commit when given a transaction. `toOthers` uses Echo's `X-Socket-ID` to exclude the originating connection on Reverb. Set `BROADCAST_QUEUE_CONNECTION` or `BROADCAST_QUEUE` to route queued broadcasts. `Testing\FakeBroadcasts` records committed broadcasts while ordinary event listeners continue to run.


`PendingRequest` wraps an `HttpClient` with a base URL, reusable headers or bearer token, query encoding, JSON, form and multipart requests. Configuration mutates the pending request. Configure `retry(attempts, delayMs)` to retry HTTP errors and transport failures, including for POST and PATCH. Buffered requests return an `Illuminate\Http\Client\Response` with `status()`, `body()`, `headers()`, and JSON access. `RequestException::$response` carries the same response object. Use `Hacklar\HttpResponses::toShape()` when passing a buffered response to code that accepts a transport response shape.

`Illuminate\Http\Client\Factory` creates a fresh pending request for each verb and accepts typed global options for the base URL, headers, and total timeout. Pass an absolute HTTP URL to an unbound factory. With `baseUrl()` configured, pass a local path starting with `/`. The example application registers the factory as a shared service.

```hack
$http = new \Illuminate\Http\Client\Factory();
$http->preventStrayRequests()->fake(dict[
    'https://api.example.test/posts' =>
        \Illuminate\Http\Client\Factory::response(dict['saved' => true], 201),
]);
$response = await $http->post('https://api.example.test/posts', dict['title' => 'Release notes']);
$http->assertSent(($request, $reply) ==> $request->method() === 'POST' && $reply?->status() === 201);
```

Use `fakeSequence()` to script retries and transport failures. `recorded()` exposes outgoing requests and their responses, including a null response for a connection failure. For a passed-through stream, recording captures status and headers and leaves the body available to the caller.

`pool()` sends named and indexed requests concurrently. Pass a positive limit to cap in-flight requests. Results include responses and per-request exceptions. Use `as()` to name an entry and `using()` to configure its pending request. For example, a pool can request a summary and an audit log at the same time.

```hack
$responses = await $http->pool($pool ==> {
    $pool->as('summary')->get('https://api.example.test/summary');
    $pool->as('audit')->using($request ==> {
        $request->withHeaders(dict['X-Detail' => 'full']);
    })->get('https://api.example.test/audit');
}, 2);
```

`batch()` builds a group for a later `await $batch->send()`. Use `before()`, `progress()`, `catch()`, `then()`, and `finally()` to observe its lifecycle. Batch results keep definition order. To run one at the end of a request, pass its deferred callback collection to `$batch->defer($request->deferred)`.

Register outgoing middleware on a factory with `globalMiddleware()` or on one pending request with `withMiddleware()`. The callback receives the outgoing request and an asynchronous continuation. Use the request and response mapping methods for a single transformation, such as `$http->globalRequestMiddleware($request ==> $request->withHeader('X-Client', 'Hacklar'))`. Request mappings run before fake matching and recording. Response mappings can update headers while a live HSL body stays available to the caller.

Use `asJson()` or `asForm()` with `post()`, `put()`, `patch()`, `delete()`, and `query()`. Use `acceptJson()` to request a JSON response and `contentType()` to set an explicit request content type. `withBody()` supplies buffered bytes for one send and reuses those bytes on each retry.

Use `asMultipart()` for multipart form fields, or call `attach($name, $contents, $filename, $headers)` to add a file and select multipart encoding. The next request combines its form fields with the queued attachments and sets the request's `Content-Type` to match the generated boundary. An attachment can be a byte string or a caller-owned HSL read handle. Hacklar reads the remaining bytes once within the request's total timeout and buffers the encoded body for retries. `open()` also accepts queued attachments and streams the response.

Use `$response->cookies()` to inspect a snapshot of the exchange's cookie jar with `toArray()` or `getCookieByName()`. Call `withCookies($cookies, $domain)` to seed the jar and reuse it for requests and retries on the same pending client. Use an empty dict to start a fresh jar. The client applies domain, path, HTTPS, and expiry rules when sending cookies, and accepts cookie updates from both buffered and streaming response headers.

`collect()` returns decoded JSON as a native `dict<arraykey, mixed>`. It preserves object keys and list indexes, wraps a scalar at index `0`, and returns an empty dict for null or missing values. It accepts the same dotted path and decoding flags as `json()`.

Use `fluent()` for an `Illuminate\Support\Fluent` projection with dotted `get()` and `set()` methods, `has()` for presence, and `scope()` for an independent nested projection. `value()` reads a literal key. Edits affect the projection and leave the buffered response available for further reads.


When a sub-minute task is due, `schedule:run` continues checking those tasks until the end of the current minute. `schedule:interrupt` asks active schedulers to stop after the current tick. Run `schedule:work` for a foreground scheduler that checks due tasks each second. `schedule:work --once` runs a single tick. Multiple schedulers can share the migrated database. Resolve `Clock` from application services for timezone-aware immutable dates. Set `APP_TIMEZONE` to choose the application timezone. Tests can supply a clock with a frozen Unix timestamp and explicitly advance it.


Generate an application job with `bin/scaffold job SendInvoice` or a console command with `bin/scaffold command ImportPeople`. The CLI equivalents are `make:job CLASS` and `make:command CLASS`. Edit the generated handler and rebuild HHBC. Its registration lives in a generated manifest so a worker can resolve a new job in authoritative mode. After adding or removing classes manually, run `bin/scaffold --refresh`.


Use `storage:url KEY TTL_SECONDS [GET|PUT]` to issue a temporary download or upload URL for the configured disk. Plain S3 disks sign a direct bucket request with AWS Signature Version 4. Local and encrypted disks use distinct signed application routes for reads and writes so encrypted files pass through the cipher. App-mediated uploads default to a 10 MiB limit, configurable with `STORAGE_UPLOAD_LIMIT`. S3 signing supports session credentials and a maximum lifetime of seven days.


Browser visitors who request HTML at `/me` are redirected to a session-backed sign-in form. The form validates its CSRF token, rotates the session on success and returns the visitor to their original local URL. Authenticated requests to `/me` return the current CSRF token in the `X-CSRF-Token` response header. JSON callers can continue using the login header and JSON response.


### Native XHP views

XHP is Hacklar's server-side view system. Write views and layouts as namespaced `xhp class` components extending `Facebook\XHP\Core\element`. Declare typed inputs with `attribute` and return a node from `renderAsync`. Use `View::page` with a `Head` for a complete page, `View::render` for a node response, and `View::document` for standalone HTML such as mail. XHP escapes dynamic text and attributes and validates the component tree. Construct a fresh node for each render. Package views are imported by Hack namespace and compiled into the HHVM repo with the application. The sign-in, recovery, email, error, and Inertia views use this path. [Sign-in component](example/xhp/Login.hack)

Use `Head::withAssets` with `ViteAssets` and a list of source entries to load scripts and styles in a standalone XHP page. Inertia uses the same resolver and supports an `asset_entries` option. `ViteAssets::url` resolves versioned images and fonts by source path. Production tags include imported styles, module preloads, and integrity attributes supplied by the build manifest. A CSP middleware can pass its request nonce when rendering tags. `VITE_DEV_ORIGIN` optionally points the example's asset tags at a separate development server. Its default uses paths on the current origin for Vite's proxy. For a standalone page that uses a separate dev origin, allow that origin in the page's CSP.

Hacklar vendors the [XHP library from Hakana](https://github.com/slackhq/hakana/tree/df4bdbe08cd676387c27d943517800f8e09b99cb/third-party/xhp-lib), with its [MIT license](third-party/xhp-lib/LICENSE). The local adaptations use HSL for async mapping and align a few imports, scalar checks, and reflection calls with the pinned HHVM release. [Upstream XHP library](https://github.com/hhvm/xhp-lib)

Run `route:list` to inspect registered methods, paths and names. Routes support a final optional parameter such as `{page?}`, a final catch-all such as `{path...}` for one or more segments, and named parameter constraints with `where`. GET handlers also answer HEAD. OPTIONS reports the allowed methods. HTML forms can send `_method=PUT`, `PATCH` or `DELETE` in a POST body.

Use `Application::route()` or `UrlGenerator::route()` to generate an unsigned named URL. Supply named string parameters, including any extra query values, and pass `false` for the absolute flag to get a path. `UrlGenerator::defaults()` fills omitted route parameters.

`Application::action()` accepts a controller class and method tuple, or a `Class@method` string. It uses the registered route's domain, parameters, and defaults, including when the route has no name. Use `UrlGenerator::to()` for ordinary application paths, `query()` to merge and encode query parameters, and `asset()` for static assets. Set `ASSET_URL` in the example application or set the asset origin with `useAssetOrigin()`. The asset origin can include a CDN path. `current($request)` uses the configured generation origin and `full($request)` uses the effective request URL.

Use `UrlGenerator::signedRoute()` for a signed link and `temporarySignedRoute()` for a deadline. The generator accepts a duration in seconds, a `DateInterval`, or a deadline as `DateTimeImmutable` or `DateTime`. `Application::signedRoute()` takes a Unix timestamp. Attach `ValidateSignature::absolute()` or `relative()` on a middleware instance configured with the same generator. Relative signatures validate the path and query across hosts. The middleware can ignore explicitly named query parameters, while expiry remains signed.

Use `formatHostUsing()` and `formatPathUsing()` to customize generated URLs. Each callback receives the root or path and the route when available. An absolute signed URL must reach the host selected by the formatter for the matching route. Use `resolveMissingNamedRoutesUsing()` for legacy names absent from the route table. To support signed links, the resolver must preserve the supplied expiry and signature query parameters. Use `withKeyResolver()` for a separate generator with dynamic keys. The first key signs new URLs, and all returned keys verify existing links.

When upgrading code that called `UrlGenerator::route()` to sign links, switch those calls to `signedRoute()` or `temporarySignedRoute()`. Convert existing Unix timestamp arguments to `new \DateTimeImmutable('@'.(string)$expires)` when calling the generator directly.


Sign-in uses replenishing token buckets on SQL by default. Set `RATE_LIMIT_STORE=redis` to share buckets through Redis. Pass a vector of quotas shaped as `shape('maximum' => 15, 'seconds' => 300)` to `RateLimiter::check`, `consume`, `clear`, or `throttleBuckets`. Each quota refills steadily. A successful consume spends one token from every quota, and a rejected consume leaves the whole group intact. Checks read available capacity, and clear resets the selected key and quota set. Middleware returns remaining-quota headers and `Retry-After` on rejection.

`RateLimiter::throttle`, `hit`, and `allow` retain the fixed-window counter API. Run `rate-limit:prune` to remove expired SQL token buckets. Redis expires full buckets automatically.

Use `Illuminate\Routing\Middleware\ThrottleRequestsWithRedis` with the core `Illuminate\Cache\RateLimiter` and a `RedisManager` for atomic fixed-window route throttling. Use `using($name)` for a named limiter or `with($maxAttempts, $decayMinutes, $prefix)` for an inline limit.

Use `DurationLimiter::block()` to wait asynchronously for a Redis slot, or `blockWith()` to run an async callback and receive its typed result. Both take the timeout in seconds and the retry delay in milliseconds. An exhausted wait throws `LimiterTimeoutException`.

Use `RequestGuard::forUser` or `TokenGuard::forUser` to resolve a typed principal for stateless routes. Handlers and authorization policies can read that value with `Request::user<T>()`. The guard also exposes the principal's string identifier through `Request::$principal`.


`Laravel\Slack` follows the Laravel Go `slack` package. A `Slack\Bot` posts a `Slack\Message` to a `Slack\Route`: a channel, sent with `SLACK_BOT_TOKEN` or the route's own token, or an incoming webhook URL. Build message text with `md()` for trusted mrkdwn, `escape()` and `markdownf()` for user text, and `mention()`, `link()` and `date()`. Messages take Block Kit blocks: `Header`, `Section` with `Field`s and an accessory, `Divider`, `Image`, `Context`, `Actions` and `JSONBlock`. They can also reply in a thread, override the bot's name and icon, and hide link previews. A message is checked against Slack's limits before it is sent, and `InvalidMessageException` lists every problem. `RejectedException::permanent()` says whether a retry can help. `builderUrl()` opens the message in Block Kit Builder.

Buttons and menus (`Button`, `Select`, `Overflow`, `UsersSelect` and `ConversationsSelect`) run a typed `Slack\Action`. Its `fields()` travel in the message, so keep them to IDs. Register each action class with the bot and route Slack's Interactivity request URL to `Bot::interactions`. It verifies `SLACK_SIGNING_SECRET` and a five-minute timestamp window, queues the action (with `Bot::useQueue`, or inline without a queue) and answers at once. The action's `Interaction` can `reply` to the user alone, `update` the message or `delete` it. `authorizeUrl` and `install` complete the OAuth flow with `SLACK_CLIENT_ID` and `SLACK_CLIENT_SECRET`. `Slack\Testing\FakeSlack::install($bot)` records posts and answers for assertions. The example posts a review with `slack:post CHANNEL REVIEW`. Its Acknowledge button replies through `/slack/interactions`.


Use `Transaction::savepoint` for an isolated nested unit of work. Pass its inner transaction to queries. A rollback discards its writes and after-commit callbacks. `Workflow::retryStep` records each attempt, applies configurable backoff and suspends the run between attempts. The callback receives an idempotency key, attempt number and optional deadline. A timeout rejects the attempt's writes when control returns to the worker. External operations can use the supplied deadline for their own timeouts. Throw `RetryAfter` to choose the next delay or `PermanentStepFailure` to stop retrying that step.

Use `PendingRequest::open` or `CurlClient::open` to receive the status and headers before consuming the caller-owned HSL response body. Close the body when finished. Use `ServerEvents::read($body)->next()` to consume complete server-sent events, including multiline data and the last event ID. Use `CurlClient::stream` for callback-based consumption. A truncated transfer raises a transport exception.

Configure outbound attempts and delays with `retry($attempts, $delayMs, $when)`. A vector of delays specifies one retry per entry. The optional callback can select eligible failures and change the pending request's headers for the next attempt. Use `totalTimeout()` to cap the whole operation. Streaming retries happen before the response body handle is returned.

Set `totalTimeout($milliseconds)` to share one deadline across retries and backoff. With cURL this covers buffered responses through body completion and streamed responses through the final headers. After handoff, the stream uses its read timeouts. Pass zero to clear the total timeout. Custom adapters can enforce the deadline during I/O by implementing `DeadlineHttpClient`. The client checks other adapters between attempts and when they return.

The sign-in page links to account creation and password recovery. Both browser flows bind their forms to the session and deliver an email with HTML and plain-text instructions. Existing JSON endpoints accept the same request bodies. The email can open a prevalidated XHP form directly. `CsrfProtection` supports session-bound form tokens, the `X-CSRF-Token` and `X-XSRF-Token` headers, and secure Fetch Metadata. Use `GET /csrf-cookie` for the browser token. `RequestGuard` resolves a principal from the whole request. Place `RequireVerifiedEmail` after authentication to require a verified account. The XHP settings page at `/account` offers password-confirmed sign-out from other devices and email changes confirmed at the new address.

Use `SessionGuard<TUser>` to resolve a typed user from a browser session through an application-provided lookup. It memoizes the lookup for the current request and checks the user still exists before allowing access. Protected handlers can read the loaded value with `Request::user<TUser>()`. The example shares that guard across sign-in and account views, uploads, private profiles, and real-time subscriptions.

To handle credentials through the guard, call `SessionGuard::withProvider()` with a typed asynchronous `UserProvider<TUser>` and a function that returns the user's principal. `validate()` checks credentials. `once()` and `onceUsingId()` authenticate the current request without creating a session. `attempt()`, `attemptWhen()`, `login()`, and `logout()` return responses carrying session cookies. A rejected credential attempt returns `null`. Return the response after the surrounding database transaction has committed. The guard publishes the rotated request identity and cookies at commit.

Use `AuthManager<TUser>` for applications with multiple named guards. Register driver and provider factories with `extend()` and `provider()`. Use `viaRequest()` for a callback that resolves a user from the request. `Authenticate::handle()` checks the configured guards in the supplied order and selects the first authenticated guard for that request. Use `guard(null, $request)` to resolve that selection in a downstream handler. Typed callback guards expose `validateRequest()` to check a request's credentials.

`AuthManager::database()` configures a session guard with a database user provider and a typed `GenericUser`. Set the lookup columns, identifier, and password column for each provider. Use `sessionGuard()` for credential login and logout. Password upgrades use the injected hasher and update the stored hash only when it still matches the one verified at login.

For generated model users, configure `AuthManager<TUser>::withEloquentProviders()` with a model query factory, typed lookup columns, and an unencrypted string password column. The provider uses the model's single persisted primary key and applies its scopes on the writer connection. Password upgrades use a scoped conditional update and preserve unrelated changes to the attached model.

Attach a `Dispatcher<SessionGuardEvent<TUser>>` with `SessionGuard::setDispatcher()` to observe credential attempts, validation, rejection, authentication, login, and logout. Login and logout listeners see the final state after the outer database transaction commits. A restored remember cookie emits a remembered login, and a session read emits at most one authentication event for that request's session version.

The CLI uses HSL request handles for stdin, stdout, and stderr. Register a command with `Console::interactive` to receive a `ConsoleIO`. Await `ask`, `choice`, or `confirm` for prompts. Use `select` and `multiSelect` for numbered menus with typed values, labels, and optional hints. Piped input and `-n` use prompt defaults. Commands that process piped data directly can await `readLine` until EOF. Use `line` or `out` for normal output and `error` for diagnostics. Use `progressEach` for collections, `progress` for manual updates, or `spin` for work with no known total. Piped output receives only the final progress message. `-q` suppresses normal output and `-v` through `-vvv` enable increasing verbosity. Tests can inject HSL memory handles.

Await `ConsoleIO::secret` for input that should stay hidden. Its optional default stays hidden too. Interactive prompts use the HSL stdin handle and require a POSIX shell and `stty` to control and restore terminal echo. In unattended mode the prompt uses its default or exits with a usage error.

Use `help COMMAND` or `COMMAND --help` for command usage. Register switches and valued options with `Console::options`. The worker accepts combined switches, for example `queue:work --stop-when-empty --max-jobs 100`.

Run `workflow:prune --hours=24` to remove old terminal runs, their attributes, tracked checkpoints, and inbox messages. A retained run ID suppresses work redelivered by an external queue. Checkpoints written before retention tracking can be associated with a run when it replays.

`workflow:show` includes a retained input and the result returned by a `workflowResult` handler. `workflow:start --purge-when-finished` clears input, output, and checkpoint and inbox contents when a run finishes. Use `workflow:cancel ID --reason=TEXT` to record a reason. Use `workflow:retry ID` on its original queue to retry a failed run. The worker gives failed steps a fresh attempt budget and keeps completed results and external idempotency keys. The new delivery has a separate identity, so an earlier delivery cannot advance the retried run. `workflow:show` includes the retry count and step summaries. `workflow:recover` requeues stranded runnable workflows. For external transport it waits a grace period before restaging a message. `waitWithin` keeps a one-shot signal timeout stable across replays. Use `parallel` with `externalStep` to overlap independent asynchronous calls and reuse each branch's checkpoint. The external callback receives a stable idempotency key.

Workflow starts accept attributes such as `--attribute=tenant=acme`. An idempotent start preserves the original run and its labels. Workflows can update a label with `Workflow::attribute`. Publishing a matching signal or inbox message wakes a suspended run on the next poll of its queue. `workflow:show ID` lists attributes and the active wait conditions. `workflow:list` accepts attribute, status, and name filters.

Register terminal listeners through the `workflow_events` package callback or the queue’s `WorkflowEvents` instance. Completion, permanent failure, and cancellation each have a typed event. Register a workflow-specific failure hook with `onWorkflowFailed` or as the final argument to `workflowResult`. The hook runs before the failure event. Pass a `WorkContext` to `startWorkflow` to preserve it across attempts and deliver it to listeners. Purge-on-finish clears the stored context. Terminal listeners run in the process that commits the transition.

Workers renew each workflow advance’s lease while asynchronous work runs. The checkpoint writes and terminal transition verify ownership in their SQL transactions. A worker that loses the lease reschedules the delivery so a current owner can continue from the last saved step.

Set `QUEUE_NAME` to choose the default queue. Pass `--queue=high,default` to a worker to check urgent work first, or use `--connection=redis` to select a connection explicitly. Packages can use `QueueConnections::add` in a `queue_connections` callback to register a named `QueueTransport` factory and a connection-specific default lane. Select the name with `QUEUE_CONNECTION` or `--connection`. `announce` and `announce:bulk` accept a queue name. Configure `SQS_QUEUE_URLS` as a JSON mapping from logical names to queue URLs when using several SQS queues. `queue:pause`, `queue:resume`, and `queue:restart` accept an optional queue scope. `queue:status` reports ready, delayed, reserved, and failed counts. `queue:clear` removes pending and delayed jobs from the selected SQL or Redis queue. On SQS the command requests a provider purge, which can also delete in-flight messages.

Set `REDIS_QUEUE_CONNECTIONS` to a JSON object mapping connection names to optional `url`, `prefix`, and default `queue` fields. For example, `{"reports":{"queue":"high","url":"redis://queue-host:6379/1"}}` gives the reports worker its own Redis endpoint and SQL outbox partition. Connections without a URL use the existing Redis settings. Their default prefix adds the connection name. Before upgrading, finish active workflows and drain staged outbox rows on custom Redis connections. Their pre-upgrade records identify only the lane, which the built-in `redis` worker still recognizes.

Use `JobQueue::pushMany` to dispatch a set of registered jobs, or `enqueueMany` to include the dispatch in a SQL transaction. Both return IDs in input order. Redis and SQS group transport requests. SQS reports mixed success with `QueueBatchFailure`, which identifies confirmed and rejected IDs. Jobs accepted by an earlier request can still run when a later request fails.

Use `Testing\Client::fakeQueue` to capture dispatches from an HTTP test, or construct `Testing\FakeQueue` for a job queue directly. Use the optional name filters to leave selected jobs live. Dispatches made in a transaction appear after commit, with their original delay recorded in seconds. The fake captures a chain by its first job and records batches separately.

Set `tries`, `backoff`, `retry_for`, `max_errors`, and `timeout_ms` per job. `JobQueue::register` takes static options. `manage` can resolve options from the payload at delivery and passes a `JobAttempt` to its middleware and handler. Use `JobAttempt::check` or `pause` for cooperative deadlines. `ReleaseJob` schedules another attempt, `DeleteJob` acknowledges the delivery, and `FailJob` ends retries. An optional failure callback receives the terminal error. The job observer includes the attempt number, connection, and queue. Use `JobLocks::withoutOverlapping` with SQL or Redis to coordinate jobs sharing a key. Tests can use `JobQueue::attempt` to inspect the outcome of one handler invocation without publishing to a queue.

For a job that needs a current model, build a `TypedJob` with a generated model's codec, such as `Users::jobModel()->required()`, and register its handler with `JobQueue::manageTyped`. `TypedJob::push`, `enqueue`, and `entry` store primary keys, including composite keys, and the names of loaded relationships. The worker restores attached models from the primary before typed middleware and the handler run, then reloads saved relation paths through their generated labels. Pass `false` to the codec method to omit relations. Use `optional()` for a nullable field and `many()` for an ordered list that drops deleted models, loads roots in batches, and restores the relation paths shared by the original models. Compose these in a `JobPayload` when the job also needs other input. A synchronous dispatch uses the caller's transaction when supplied. For handlers that accept row shapes, call `asRows($rowKey, $toRow)` on the codec before choosing `required()`, `optional()`, or `many()`.

Missing required models and invalid payloads fail permanently by default. Set `fail_when_missing_models` to `false` to acknowledge a delivery, stop a chain without calling its success or catch callback, or skip a batch member so the other members can finish. The typed failure hook needs a hydrated model. Database lookup errors follow the job's retry policy.

Each chain or batch member uses its own policy, including its retry budget, delay, and deadline. Its handler and failure hook receive the member’s name, payload, and physical attempt number. SQL starts the retry window when the member is staged. Existing deliveries with no timestamp start that window when they are first claimed.

Use `JobQueue::dispatchSync` to run one attempt in the calling process and receive its error. Pass an open SQL transaction to make it available as `JobAttempt::$transaction`. The handler can read uncommitted rows through that transaction and its writes roll back with the caller.

Use `queue:work --concurrency=4` for overlapping jobs and `--max-time=SECONDS` or `--max-jobs=N` to stop after in-flight work finishes. `--sleep=SECONDS` controls idle polling. Inspect exhausted deliveries with `queue:failed`, retry them with `queue:retry all`, or remove them with `queue:forget ID` and `queue:flush --hours=N`. Cloud failures are managed in the Cloud dashboard.

`queue:work --timeout=SECONDS --tries=N --backoff=SECONDS,...` sets fallback policy for jobs on that worker. Per-job settings take precedence. A zero timeout disables the deadline and zero tries allows unlimited attempts unless the job sets a retry window. Deadlines are cooperative in HHVM. Use the attempt's `pause()` or `check()` during long work. A timed-out attempt emits `JobTimedOut` and follows its retry policy. Set `fail_on_timeout` in the job policy to record the timeout as a terminal failure.

A running daemon stops after its in-flight work on SIGTERM or SIGINT and reports `WorkerStopReason::Interrupted`. Send SIGUSR2 to pause polling and SIGUSR1 to resume it. HHVM reserves SIGQUIT and SIGCONT, which Laravel uses, for itself. A paused worker sleeps for `--sleep` seconds between checks, or one second when the sleep is zero. Listeners receive `WorkerInterrupted`, `WorkerPausing`, and `WorkerResuming`.

`queue:retry ID...` accepts multiple delivery IDs. Use `queue:retry --queue=NAME` to retry every failed delivery on that lane. `queue:prune-failed --hours=N` removes records older than the cutoff and defaults to 24 hours. These commands accept the same connection and queue filters. `JobQueue::failedJobs()` provides typed lookup, counts, and retention operations for the selected lane. Artisan emits `JobRetryRequested` with the failed record before requeueing it.

`--rest=SECONDS` waits after each batch with a completed delivery. `--force` permits deliveries during maintenance and still respects paused queues. The daemon exits with status 12 after a batch or poll that exceeds `--memory`. The default is 128 MiB. Use `--memory=75%` for a percentage of the configured HHVM memory limit, or `--memory=0` to disable this worker limit.

`queue:work --once` uses the single-run worker path and sleeps once if it cannot reserve a job. Daemons emit `Looping` before polling available queues. A response listener can return `EventDecision::veto()` to skip the current poll.

Packages can register process-local work through a `ticks` callback. `Ticks::register` accepts a named interval in milliseconds, optional jitter, a host filter, and startup and shutdown options. Queue workers and commands registered with `Console::longRunning` run these ticks. Each tick waits for the previous invocation to finish. SIGINT and SIGTERM stop new work, drain in-flight work, and run any configured shutdown ticks.

Append work to an active chain or batch with `JobGroups::append`. New groups stop pending work after a terminal failure by default. Set `allow_failures` on a batch to let its other items finish, and provide optional `catch` and `finally` entries as registered jobs. Successful groups can queue a completion job. The worker stages callbacks in the transaction that records the corresponding group transition. Use `JobGroups::failures` to list failed item positions, names, and exception types. `queue:prune-batches --hours=N` removes finished group records and their stored items after the retention interval.

Chains and batches can span lanes and durable connections that share the same SQL database for group state. Open the queues from the same `QueueConnections` registry when using multiple connections. Set `connection` and `queue` on a `GroupEntry` to route that member. A group can set the same fields as defaults in `JobGroupOptions`. A member's lane takes precedence, followed by the group's explicit lane on the same connection, the job policy's `queue`, and the destination's default lane. Each member keeps its resolved route through retries. Appended jobs resolve their routes when added. Completion, catch, and finally jobs default to the originating queue and can specify their own routes.

Keep named workers on distinct physical queues, using separate Redis namespaces or SQS queue URLs when they share a lane name. Named SQL connections have independent job partitions. Finish active workflows and drain pending jobs on custom named SQL connections before upgrading from lane-only storage.

The example CLI accepts `queue:group chain "first message" --members='[{"message":"second message","queue":"reports"}]'`. `queue:append` accepts the same `--members` list. For append and retry, select the group's originating connection and lane with `--connection` and `--queue`.

Run `queue:retry-batch ID` with the original queue and connection to retry failed members of an uncancelled batch created with `allow_failures`. Completed items and nested workflow checkpoints are preserved. A new settlement can enqueue `finally` again, while the catch callback is dispatched once per batch. Older batches without a recorded queue route keep their existing delivery-level retry behavior.

Inside a managed batch member, use `JobAttempt::batchId` to identify the batch. Use `addToBatch` for jobs, `addStepsToBatch` for jobs and nested chains, or `cancelBatch` to skip the remaining work. The worker applies these changes in the transaction that records completion. If the same attempt adds steps and cancels the batch, the added steps count toward progress and remain dormant.

Use `JobGroups::dispatchPlan` with a `JobGroupPlan` to put a batch inside a chain or a chain inside a batch. Each plan step is `shape('job' => $entry)` for a registered job or `shape('group' => $childPlan)` for a nested plan. A batch starts its branches together. Its progress counts the jobs in each chain branch and counts each nested batch as a single step. A job in a branch sees the nearest enclosing batch through `JobAttempt::batchId`.

Use `JobGroups::appendSteps` to add jobs or nested plans to an open group. It accepts an optional transaction. Managed chain jobs can read `JobAttempt::chainId` and call `prependToChain` to run steps immediately after the current job or `appendToChain` to put them at the end. Each call preserves the order of its steps. When a job prepends more than once, its most recent call runs first. A direct batch member can use these methods to start a new chain branch in the same batch. Added steps use the group's stored routing defaults and are committed with the successful attempt.

A managed standalone job can also prepend or append steps. When the job succeeds or explicitly deletes itself, the worker starts a chain on its current connection and lane. An entry can override that route. Release and failure discard the requested steps for that attempt. With Redis and SQS, the worker records the continuation in SQL before acknowledging the source delivery. If the broker redelivers a source with a recorded continuation, the worker acknowledges it without starting another chain. Apply the SQL migrations before running updated workers.

When a child finishes, the parent waits for its completion callbacks to succeed or exhaust their own job policies. Nested callbacks can run on separate lanes. If a branch in an allowed-failure batch fails, `retryFailed` restarts the failed job on its stored route and releases the rest of that branch after the retry succeeds. A default missing-model skip stops just that branch. Discover child IDs with `JobGroups::children` or `queue:children ID`. Use `Testing\FakeQueue::plans` to assert on nested dispatches.

An `InertiaProp` resolves an asynchronous value when the visit requests it. It supports deferred groups, optional and always-loaded values, once-only keys, append/prepend/deep merges, scroll metadata, and per-prop error rescue. The directory uses a lazy prop so partial visits can skip the search query.

Generated models accept `has_one_through` and `has_many_through` relationships. Set `local` and `foreign` to the parent and target keys, then set `through`, `through_local`, and `through_foreign` for the intermediate table. The generated `load…` methods fetch relations for multiple parents in batches of 250 keys.

Configure polymorphic relations with `morph_to` field and target mappings. Choose stable aliases for each type. `morph_one` and `morph_many` reference a child relation and alias. Polymorphic pivot relations add a type column and alias to ordinary pivot configuration. Generated APIs provide typed variants, eager loading, relation predicates and association updates. An ordered `has_one_of_many` or `morph_one` uses a primary-key tie break. A `has_one_of_many` selects one matching row per parent from non-null order values. Filters chained onto the relation query apply to that selected row. Use `latestOfMany()` or `oldestOfMany()` to rank by the related primary key. When given a different field label, both helpers break ties by the highest primary key. Use `ofManyColumns()` with an ordered vector of `tuple(RelatedFields::field, Direction::ASC)` pairs to select the smallest or largest value at successive tie breaks. An omitted primary key breaks remaining ties by its highest value. Pass a synchronous callback as the second argument to `ofManyColumns()` to restrict the candidates before ranking. The callback receives the typed related builder and can add `where` clauses or grouped filters. The callback runs once when `ofManyColumns()` configures the rank, and its filters apply to every ranking field. Set global-scope removals and post-selection filters on `getQuery()`. Candidate callbacks accept predicates only, so limits, ordering, and projections belong outside the callback.

Use `$user->profileNoteRelation()` or `$post->notesRelation()` to work with a direct `MorphOne` or `MorphMany` object. Chain typed filters on `getQuery()` and use `getResults()` to load the related model or models. `make()` builds an attached child, `create()` saves a new child, and `save($child)` assigns and persists an existing child. These writes set both morph fields and run model lifecycle callbacks. `MorphMany::one()` uses the same scoped query to retrieve a single child. Use `latestOfMany()`, `oldestOfMany()`, `ofMany()` or `ofManyColumns()` on a `MorphOne` to rank candidates within its declared morph type and owner key.

Use `$note->subjectRelation()` to work with a direct `MorphTo` object. `getResults()` and the existing `$note->subject()` both return the typed target. The relation accepts a `constrain(shape('post' => $callback))` option for the declared post scope, which receives a `PostsQuery`. Call `associate(new NotesSubjectPost($post))` to set the type and key and cache the selected model. `dissociate()` clears both fields for nullable relations. Call `save()` to persist either change.

Pass polymorphic labels such as `NotesRelations::subject` to `with()`, `load()`, and `loadMissing()`. Use `$subject->morphWith($selectPost, PostsRelations::author)` to load nested relations for the selected model type. The selector returns the matching model or null. Reverse polymorphic relations and polymorphic pivot relations support ordinary nested `with()` calls.

Use `$subject->morphWithCount(shape('post' => vec[PostsRelations::notes->count()], 'member' => vec[UsersRelations::posts->count()]))` in `with()` or `load()` to count relations on each concrete target. Read projected counts with `getAggregate()` on the loaded target. Chaining `morphWithCount()` replaces the list for each alias supplied. If the same relation has multiple independent count selections, the latest selection supplies its counts.

Use `$subject->constrain(shape('post' => (PostsQuery $query) ==> $query->where(#rating, 5.0)))` to filter a concrete target during eager loading. Chain `constrain()` with `morphWithCount()` and `morphWith()` to share one target plan. The latest callback for each alias configures its query once before key batching. A filtered target is stored as null in the relation cache. The generated `loadSubject()` helper also accepts per-alias constraints.

Model queries offer typed `min`, `max`, `sum`, `average`, `countDistinct`, and `numericStats`. Add `stats: true` to a has-many relation for a generated summary over a set of parents. JSON query methods accept a typed string column and a path vector of object keys or array indexes. Use `whereJsonEq`, `whereJsonIn`, `whereJsonHasKey`, `whereJsonContains`, `whereJsonLength`, `pluckJson`, or `orderByJson`. Offset pagination supports JSON ordering. Cursor pagination uses ordinary columns.
