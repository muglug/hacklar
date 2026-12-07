# PHP Laravel parity migration

The PHP framework is the behavioral and naming reference. Approved adaptations include native async MySQL, PDO SQLite, XHP views, typed model attributes, and whole-row `save()` for existing models. Components without an upstream counterpart belong in `src/HackCompat`, or in `packages/hacklar-extensions` while their area's port is in progress.

The reference is `laravel/framework` commit `3d734d9102aa3794a3f4dd429e60fcfdca23712a`. `laravel-parity.json` pairs 261 Hacklar declarations with their PHP source paths. The snapshot in `laravel-parity-upstream.json` covers 378 PHP source files, including required parents, interfaces and traits. It records verified Git blob hashes, signatures, documented contracts, trait aliases and source locations. The manifest pins its checksum.

`bin/laravel-parity --report` compares effective APIs rather than direct method-name lists. It reports missing and unexpected methods, visibility/staticness, required and total parameter counts, parameter names/defaults/types, variadic/reference behavior, return contracts and extension dependencies. Inherited and trait methods retain their declaring source. Explicit forwarding edges cover Eloquent's model/query forwarding; documented macro methods are included. Unresolved external dependencies remain visible. Static comparison still requires behavioral tests and review of dynamic dispatch, type adapters and callback semantics.

`--check` rejects new or changed findings and stale baseline entries, along with source correspondence errors. `laravel-parity-baseline.json` records existing unresolved work; it is not a list of approved exceptions. `--strict` fails while any structural finding remains. Neither mode certifies behavioral parity.

```sh
bin/laravel-parity --check
bin/laravel-parity --report --class 'Illuminate\Database\Eloquent\Model'
bin/laravel-parity --strict
# Refresh only from the exact pinned upstream checkout; requires PHP for tokenization.
bin/laravel-parity --refresh-upstream /path/to/framework
# Review the report/diff before recording the remaining debt after a change.
bin/laravel-parity --write-baseline
```

The tokenizer uses PHP's native lexer during snapshot refresh. Ordinary audits and CI consume the snapshot offline and require only Python. Audit regression tests verify inheritance/traits/forwarding, nested signatures, documented methods, signature drift, missing APIs, snapshot tampering and the debt gate.

## Changes implemented

- Ported framework classes use Laravel's `Illuminate` names at the mirrored `src/Illuminate` paths, and the audit compares them with the pinned sources by identical name. Features from Laravel Go/Rust with no framework counterpart use `Laravel\<Package>` under `src/Laravel`. Hack-only APIs use `HackCompat` under `src/HackCompat` when permanent, and `Hacklar` in the extension package while transitional.
- 140 custom feature and runtime helper files moved into the extension package. Build, format and development watch targets include it.
- Routing respects the requested method and registration order before returning 405. Automatic OPTIONS uses status 200 and registered allowed methods.
- Requests expose bound typed routes. Each request gets its own parameter values, and the CLI retains the route-list row format through an extension projection.
- Request input merges query values with the selected body source, retains query arrays, and uses PHP-style JSON decoding behavior.
- Validation accepts numeric strings, skips ordinary rules for absent optional fields, measures text in characters, and accepts general calendar date formats.
- Service rebinding discards cached singleton instances. Broadcast failures stop ordinary listener dispatch.
- Transactions admit ordinary calls on the same connection through an async-local scope, nest using savepoints, allow caught statement errors to commit, and support concurrency retry attempts.
- Query builders mutate in place; existing independent branches use explicit clones. Unfiltered model writes are allowed. Common query method names now use `where`, `whereBetween`, `whereLike` and `lockForUpdate`.
- Cache values accept general values; nonpositive TTLs delete values; missing database counters return false. Cache reads support defaults, writes and deletion return success, and pull uses get followed by forget.
- Sessions age flash keys on save, use last-writer-wins snapshots, retain the previous session on default regeneration, and support explicit destruction. Dotted keys traverse nested arrays, including sparse numeric keys. Flash, now, keep, and reflash use the session attribute values and track their age in `_flash`. Existing session envelopes are restored into that representation.
- Session data APIs support bulk dotted writes, subsets, presence checks, counters and flashed old input. The typed session store preserves vec and dict values through persistent round trips.
- The array and null handlers integrate with `StartSession` through its typed storage contract. The array handler supports per-write expiry and garbage collection.
- The typed session manager lazily resolves and caches handlers and supports custom factories, default switching, and cache reset. StartSession opens a fresh Store for each request.
- The file session handler shares binary-safe entries across processes through atomic writes and locked cleanup. Explicit garbage collection rechecks the current file under the write lock.
- Bcrypt uses the upstream hashing contract and abstract hasher, with constructor and per-call options, optional byte limits, algorithm verification, metadata, configuration verification and fluent rounds. Account configuration lives in the extension package.
- Generated models expose mutable scalar properties, typed label access, dirty tracking, instance lifecycle events, encrypted values and primary-backed refresh. `find`, `create`, ordinary query reads, pagination entries, typed relationships and queued-model restoration return attached models.
- Generated model instances apply mass-assignment policies and automatic timestamps. Direct relationships expose `BelongsTo`, `HasOne`, and `HasMany` objects with a typed related query. The audit includes their upstream inheritance and forwarding surfaces.
- Eloquent applies global scopes on cloned builders. Instance refresh and queued restoration use the unscoped primary connection. Offset, simple, and cursor pagination return typed paginator objects with attached model items.
- Length-aware paginators build Laravel's numbered URL windows and render default controls as XHP. `linkCollection()` exposes typed link data for custom rendering.
- Opt-in soft deletion applies a default scope to generated queries and supports instance and bulk restore and force deletion. Soft deletion reloads the persisted timestamp fields and leaves unrelated local edits pending.
- Model events support ordered, typed sync and async listeners and explicit observer maps registered by class. Quiet operations silence model events within their own async scope.
- Generated direct relationship labels support typed cache access, lazy loading, `load`, and `loadMissing`. Refresh reloads cached direct relationships. Builders can eagerly load those labels in batches using `with()`, `without()`, and `withOnly()`.
- Builders and direct relations support `firstOrFail()` and `sole()` with typed missing-record and cardinality exceptions. Keyed models also expose generated `findOrFail()` methods with ordered typed identifiers. Missing-model exceptions render as HTTP 404.
- Pending HTTP requests mutate in place. Retry arguments, callback inputs, HTTP error eligibility, POST retries and response-exception defaults follow the pinned PHP implementation. Retry-After no longer overrides the configured delay.
- Buffered HTTP client calls and request exceptions expose the canonical response object, with status predicates, headers, cURL transfer metadata, JSON lookup and throw helpers. Exception messages follow the global or per-request body truncation policy. The extension retains a typed shape adapter for existing consumers.
- The HTTP factory supports typed defaults, URL-matched fakes, response sequences, and recorded exchange assertions. Fakes also work with native HSL streams. Recording a passed-through stream leaves its body available to the caller.
- HHVM has no asynchronous signal delivery. Queue daemons dispatch pending signals between loop steps and raise `WorkerInterrupted`, `WorkerPausing`, and `WorkerResuming` at the next step instead of inside the handler. A termination signal also calls the daemon's interrupt hook so Artisan can cancel the idle sleep. HHVM reserves SIGQUIT and SIGCONT, so SIGQUIT does not interrupt a worker and SIGUSR1 resumes one instead of SIGCONT. Jobs are not notified of signals yet (`Interruptible` and `JobInterrupted`).
- HTTP pools and batches use native awaitables with bounded concurrency and typed keyed results. Batch callbacks expose response and transport outcomes. Deferral uses the caller's deferred callback collection.
- HTTP middleware wraps fakes and live transport calls for each retry. Response transformations preserve native stream ownership and release replaced streams.
- Eloquent session authentication uses scoped generated model queries and persisted identifiers. Conditional password rehash writes through the scoped builder and preserves unrelated dirty attributes.
- Encryption exposes the canonical contracts, key management, payload validation and cookie prefixes. Serialized arrays use HHVM's PHP-compatible wire format. Existing string storage uses the string methods. Environment configuration and encrypted-column rotation live in the extension package.
- The encryption service provider binds a shared encrypter and both typed encryption contracts. It reads app and previous keys from the typed configuration binding.
- The core rate limiter exposes Laravel counters, timers, callback gating and named limit descriptors. Named callbacks resolve distinct fallback keys for stacked limits. The custom quota and token-bucket interface is `Hacklar\RateLimiter` in the extension package. Missing queued models fail by default. Single-server schedule claims require opt-in.
- The typed routing middleware uses named or integer throttle settings, handles stacked and response-dependent limits, and returns rate-limit headers through the application exception handler.
- Redis route throttling uses atomic fixed windows for admission and server-derived expiry for retry headers.
- `Application::configure()->create()` uses the canonical application builder with a base path and typed registration callbacks.
- HTTP startup calls the provider registration and boot stages before dispatch. Each application can attach callbacks before and after a stage. Providers registered after boot initialize immediately.
- `withMiddlewareConfiguration()` applies typed global middleware selection, replacement, removal and ordering before HTTP dispatch.
- Route middleware accepts typed references to aliases and nested groups. The router resolves names before building the route middleware stack and rejects unknown or cyclic references.
- Global and route middleware run through a shared typed async pipeline. Pipes preserve order and short-circuiting, and pipeline cleanup runs after either completion or failure.
- The bound HTTP kernel handles bootstrap and request termination. The public entry point sends the response before terminating, and the testing client invokes the same lifecycle without emitting a response.
- The default kernel emits `RequestHandled` before sending the response and `Terminating` afterward. It then drains request-owned deferred work and awaits the application's terminating callbacks in registration order.
- Artisan and the scripted console test helper use the typed console kernel, which boots the existing command registry and passes through input, output, and exit status. Its optional termination callback receives the original arguments and status.
- Offset and cursor pagination resolve their named input and path from the current async request, including during response streaming and termination. `withQueryString()` retains filters while each URL replaces its own position parameter. Explicit resolvers and CLI defaults remain available.
- Length-aware, simple, and cursor paginators export their Laravel navigation fields with an explicit typed item projection. `toJson()` and `toPrettyJson()` serialize the projected data and metadata.
- Typed resource routes expose action selection, naming, parameters, and middleware. PUT and PATCH share a named update route.
- Gate and FormRequest honor typed authorization responses and carry denial messages, reason codes, and statuses. The existing typed Gate continues to resolve one policy callback per instance.
- Request headers and cookies expose typed lookup and presence methods. Header names are case-insensitive. Bearer token extraction follows the pinned PHP request API.
- Typed content negotiation shares Accept parsing between `accepts()`, `prefers()`, and JSON preference checks. Explicit preferences honor zero-quality exclusions, and open requests keep the caller's first offered type.
- Server responses expose typed status, body, original content, headers, cookies, and exception methods. Repeated header lines preserve their order, and body metadata access leaves streaming sources unread.
- `Request::all()` includes multipart uploads while retaining nonempty input at the same paths. `allFiles()` returns a recursive case type with typed file leaves and nested lists or dictionaries.
- Request presence and subset methods include uploaded files. `inputValue()` and `filled()` inspect body and query input, preserving present nulls and supporting wildcard navigation where Laravel uses `data_get`.
- `queue:work` uses `Illuminate\Queue\Worker` with typed `WorkerOptions`. It processes ordered lanes through asynchronous job callbacks. Artisan workers also supply a dispatcher to the transport, which emits typed polling, delivery, release, failure, and attempt events. Timeouts emit `JobTimedOut`. Daemons handle SIGTERM and SIGINT as interruptions, pause on SIGUSR2, and resume on SIGUSR1, emitting the matching worker events.
- The typed bus dispatcher resolves through both bus contracts and uses the configured queue for named payloads. Automatic dispatch returns a shape containing the command result or queue delivery ID.
- Eloquent local scopes run typed callbacks on the current concrete builder and group the filters added by each callback. Callbacks can capture arguments and retain fluent ordering and eager loading.
- Typed nested eager paths are selected through `with()` and reuse each common prefix's batched results and cached model instances.

## Model attributes and Hack capabilities

Generated scalar column properties retain their SQL names and Hack types. Schemas can use typed `getAttribute` and `setAttribute` labels for encrypted attributes and columns whose names are reserved by the model. Ordinary models are mutable. `fill`, `update`, `save`, `refresh`, and `delete` retain the same instance. `fresh` loads a separate instance, and a clone starts with an independent copy of the scalar column state.

`HidesAttributes` applies an instance's visible and hidden names to `attributesToArray()`. The projection reads current properties and casts only the selected attributes. Class constants supply the default names, and clones retain independent visibility state. Explicit `toArray()` also includes cached relations through the same visibility policy and guards circular graphs. Date normalization remains open.

Existing-model `save()` writes each schema-writable column other than primary keys, `id`, and the creation timestamp. It generates the update timestamp when enabled and reloads the saved row from the primary. Partial `update(shape(...))` applies mass assignment, persists and refreshes the accepted fields and automatic update timestamp, and leaves other in-memory edits pending. Inserts keep SQL defaults for omitted fields.

`HasAttributes` keeps the raw snapshots and change history. `getCasts` reports PHP-style cast names. Dirty tracking supports previous values, discarding changes, string/list/variadic filters, empty-filter semantics, float epsilon comparison, and encrypted-key rotation. When discarding from a partially initialized model resets a previously assigned property to its type's empty value, use `setAttribute` to explicitly assign that same value before inserting. Hack cannot return an initialized property to its uninitialized state.

Generated models declare schema casts through `HasAttributes`, with model defaults from `casts()` and per-instance overrides through `mergeCasts()`. The casts shape serialization while public properties and SQL writes use the model's typed storage values.

`getRawOriginal`, `getChanges` and `getPrevious` accept readonly receivers and use `[]` contexts. They return copies of scalar dictionaries, so callers can inspect them from pure code without obtaining mutable model references. `setRawAttributes` and `discardChanges` require `[write_props]`. These annotations apply to specific contracts; full accessors keep the capabilities needed for custom casts, configuration, caching and eventual lazy relationships. Readonly references do not freeze other references to the same object or intercept property writes. Context constants/dependent callback contexts can describe future effect-aware casts; the current cast pipeline retains its actual capabilities.

The native checker verifies readonly and capability failures and trait-private visibility using fixtures in `tests/invalid-hh`. Both checkers reject invalid types assigned to generated properties and invalid typed column operations.

References: [Laravel accessors and mutators](https://laravel.com/php/docs/13.x/eloquent-mutators), [Hack readonly syntax](https://docs.hhvm.com/hack/readonly/syntax/), [Hack capabilities](https://docs.hhvm.com/hack/contexts-and-capabilities/available-contexts-and-capabilities/).

## Remaining parity work

This is an initial migration, not a completed PHP-compatible framework.

- Public methods and signatures still differ in mapped classes. The audit reports these for review; moving or renaming a class does not certify its implementation.
- Soft-delete builders expose typed `restoreOrCreate()` and `createOrRestore()`. A native duplicate-key failure rolls back its creation savepoint, then looks up the matching model on the primary and runs its restore lifecycle. Successful models retain their original executor and concurrent sibling work stays outside the savepoint.
- Observer discovery, custom model events and dispatcher integration, declarative local scopes, bulk timestamps, and remaining casts are open. Nested instance loading, polymorphic eager loading, exact one-of-many constraints, and remaining relation objects still need work, along with paginator rendering, serialization and request binding, and Laravel’s full queued model identifier and relation restoration.
- Full kernel bootstrapping, provider discovery and deferral, nested and singleton resources, validation rule factories, and parts of the session and authentication APIs still need the remaining Laravel lifecycle, validation API and middleware contracts.
- The core `QueueManager` resolves transports. `Hacklar\QueueConnections` registers workflow drivers and opens the extension job queues. Queue worker, bus and remaining transport contracts still need to be ported.
- Framework code still imports extension types and runtime bridges. Physical package separation is complete; dependency separation is not. The audit lists those imports explicitly.
- HTTP retries and deadlines, hashing drivers, session handler integration, and remaining service APIs need further source-level and runtime parity checks.
- The extension package's workflow and other custom APIs deliberately make no PHP Laravel compatibility claim.
- The old transactional record service is now `Hacklar\RecordRepository` in the extension package. Its generated `*Records` wrappers remain available to existing extension callers.

## Verification

CI runs seven jobs covering HHVM SQLite/CLI, MySQL, HTTP, Redis, native Hack types, Hakana, and WebSocket gateways. Model regressions cover object identity, clone isolation, readonly inspection, public fields, encrypted attributes, lifecycle, partial writes, and primary reload after database triggers. Runtime checks use the pinned HHVM v6 container.

Local `make check-format check-hakana test-models` and `make check-hh` pass. The native checker verifies 21 shared and three native-specific negative fixtures. Hakana verifies the shared fixtures with recursive case types supported. Generator checks include generated-file drift and 16 generator tests. The audit has 14 regression tests.
