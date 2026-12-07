# Behavioral parity handoff

The user wants continued PHP Laravel behavioral parity, with canonical file, folder, class and method names so comparisons are auditable. Commit and push tested checkpoints. Do not interpret a green regression suite or a clean naming check as completed parity.

Approved adaptations are native asynchronous MySQL, PDO SQLite, no PostgreSQL, XHP views, typed model attributes, and whole-row `save()` for existing models. Respect Hack/HHVM types and asynchronous I/O. Components without a PHP counterpart belong in `packages/hacklar-extensions`.

Framework APIs use the Laravel `Illuminate` namespaces. Hacklar-specific APIs use `Hacklar`. Database, Redis, storage, cookie, and built-in queue identifiers continue to address existing persisted state.

## Completed checkpoints

- `db95496`: model writes retain the original object and explicit clones retain independent scalar snapshots. The model write checkpoint below replaces the earlier immutability policy.
- `131bcd8`: encryption contracts, constructor/key management, PHP-compatible serialization defaults and explicit string methods; session dotted lookup/write/removal, defaults and pull; canonical cache-backed rate-limit counters and callback gating. The old quota/token-bucket API is now `Hacklar\RateLimiter` in the extension package. Existing encrypted storage uses string methods to preserve its wire format.
- `6897c90`: pending-request configuration mutates in place. Retry arguments, callbacks, delay arrays/functions, POST replay, HTTP-error eligibility and response-exception defaults follow the pinned PHP implementation. Automatic Retry-After delays and the unkeyed-POST replay restriction were removed. Transport failures still throw.
- `ea5d30c`: the audit uses source-backed declarations, inheritance, traits/aliases, documented methods, explicit Eloquent forwarding and signature comparisons. All seven CI jobs passed.
- `52b11c9`: Eloquent reads return attached models across `get`, `first`, batching, pagination entries, generated relationships and queued model restoration. Typed relation methods use the parent model’s executor and batched helpers return attached targets. Queued model restoration uses the write connection and keeps the durable identifier format. Row users can project via `toRow()`, `findRow`, `Hacklar\EloquentRows`, or the queue extension’s `JobModel::asRows()`.
- `91a675f`: session flash data uses Laravel’s `_flash` age metadata and supports dotted keys, `now`, `keep`, and `reflash`. Session attributes retain native Hack serialization to preserve vec and dict values. Old session envelopes remain readable.
- `5d12fc4`: model instances apply assignment guarding and automatic timestamps. Generated direct relationships return typed relation objects. Explicit access to the related builder uses `getQuery()`.
- `c5a897c`: encryption uses the canonical payload and authentication helpers plus `CookieValuePrefix`. Environment configuration and encrypted-column rotation live in the extension package. The cache limiter supports named callbacks, stacked fallback keys, and the core `Limit`, `GlobalLimit` and `Unlimited` descriptors.
- `e4d5113`: buffered HTTP calls return `Illuminate\Http\Client\Response`, and retry exceptions retain that response. The typed routing middleware supports named, stacked and response-dependent throttles, with application-rendered rate-limit responses.
- `04d4d5f`: buffered responses preserve cURL transfer metadata and expose Laravel’s exception-body summaries and truncation settings. The streaming extension retains its typed handle interface.
- `ce0f71d`: `Application::configure()->create()` builds the application through the canonical `ApplicationBuilder`. Session data methods cover nested and bulk writes, subsets, presence, counters and old input.
- `36de064`: the application registers and boots typed service providers, including providers added after startup. Provider class lists use `ApplicationBuilder::withProviders()`.
- `b2a483d`: `Hacklar\QueueConnections` owns workflow driver registration and opens extension job queues. The core queue manager selects the transport and exposes its default driver.
- `700d134`: route registration creates typed `Illuminate\Routing\Route` objects. Matching binds a request-owned instance, middleware runs through the router, and `route:list` projects the route objects to compatibility rows.
- `051d6a6`: model global scopes apply to query clones, with an explicit unscoped path for queued restoration and instance refresh. Eloquent pagination returns typed paginator objects, retains earlier cursor token compatibility, and has extension adapters for row shapes.
- `e17d1a2`: the typed container tracks registered and resolved services, restores a shadowed factory when an instance is forgotten, and detects circular dependencies. Form requests run preparation, async authorization, typed validation, and completion hooks before dispatching the route action.
- `d8f41ca`: generated model scalar properties are mutable and support readonly parameters. `save()` writes every schema-writable field except identity and creation columns, refreshes the update timestamp, and reloads the same instance from the primary. `update(shape(...))` writes and reloads only the accepted fields plus the update timestamp, with other edits still pending in memory.
- `36eff1c`: HTTP startup registers and boots providers through typed `RegisterProviders` and `BootProviders` stages. The app exposes per-stage callbacks. Resource routing registers typed CRUD actions with naming and selection options. PUT and PATCH share one update definition.
- `e9aafd3`: generated models can opt into soft deletion with a nullable timestamp column. Scoped reads hide deleted rows. Instance and bulk restore, force deletion, and queued restoration use the original key and the compatible query scope.
- `b7e667f`: Gate and FormRequest accept typed authorization decisions. Access responses carry a denial message, reason code, and HTTP status through `AuthorizationException`.
- `3fa39df`: generated models support ordered, typed lifecycle listeners and observer maps registered by model class. Quiet operations suppress lifecycle events within the current async scope.
- `a0776a9`: requests can merge and replace typed form, query, and decoded JSON input. Dotted paths preserve nested values, and `mergeIfMissing` checks query fallback and treats a present null as present.

- `7d34da0`: tracked Hack sources and negative fixtures use the four-space `.hhconfig` format. The parity audit ignores signature trailing commas, and scaffold output uses the project indentation without requiring the formatter at runtime.
- `d52530b`: generated direct relationship labels support typed relation caching, lazy reads, `load`, and `loadMissing`. Model refresh reloads the direct relations that are already cached.
- `31290a3`: Redis route throttling uses atomic fixed windows and tracks admission and response headers per request. It supports named, stacked, and response-dependent limits.
- `7544b9a`: authored and generated Hack declarations around checker suppressions use four-space indentation. Model templates apply indentation before formatting the protected lines.
- `685814c`: Eloquent builders and direct relations support `firstOrFail()` and `sole()`. Missing records render as HTTP 404. A `sole()` query with multiple matches raises the typed cardinality exception.
- `3e575ba`: the application builder's typed middleware configuration edits the global stack and retains the existing callback registration API.
- `74eea33`: keyed generated models expose typed `findOrFail()` on model classes and query builders. Missing exceptions retain identifier values in primary-key order.
- `ae64853`: array and null session handlers implement the typed session storage contract. Array sessions retain complete entries and support expiry and collection. The null handler accepts writes and returns an empty session on the next request.
- `4c2ed13`: Eloquent builders accept typed direct relations through `with()`, `without()`, and `withOnly()`. They use batched matching for reads, grouped results, and pagination.
- `c66d902`: `EncryptionServiceProvider` builds a shared encrypter from typed configuration, including raw or base64 keys and keys retained for decryption. Both encryption contracts resolve the same instance.
- `3f2d241`: length-aware paginators expose typed link collections and render page controls as XHP. Page windows retain query parameters and fragments.
- `8fd7c0f`: requests expose case-insensitive header lookup, case-sensitive cookie lookup, and the pinned PHP bearer extraction behavior through the typed input concern.
- `b7f36b7`: `queue:work` uses `Illuminate\Queue\Worker` and typed worker options. The existing transports and workflow operations provide per-lane job callbacks.
- `1aa655c`: Eloquent builders apply typed local callbacks through `callScope()` and `scopes()`, grouping the newly added predicates and preserving the original builder and its other settings.
- `de4b9da`: the example selects session drivers through `SessionManager`. It caches typed handlers and opens a fresh request store. Custom factories can register more drivers.
- `1306fd8`: request input collection merges multipart files into blank fields and offers dotted selection. Uploads use a recursive Hack case type. Hakana analysis was temporarily paused for checker support.
- `e1f4a32`: the typed bus dispatcher handles direct callables and queueable named payloads. Both contracts resolve the same application dispatcher and reuse the existing queued job pipeline.
- `4c32b3f`: Eloquent builder eager loading accepts nested typed labels. Shared paths reuse the same relation queries and cached instances.
- `93ada29`: route middleware supports typed aliases and nested groups registered through the router or application configuration.
- `67791a7`: queue workers emit typed startup, idle, lane pause and resume, and stop events. Stop status and reason preserve CLI shutdown behavior. Delivery metadata reflects the existing boolean queue adapters.
- `45239d6`: soft-delete builders expose typed `restoreOrCreate()` and `createOrRestore()`. Duplicate-key fallback reads on the primary and runs the existing restore lifecycle on the same model instance.
- `92395b6`: requests expose typed presence, filled-value, and subset methods. Keyed input and client response JSON share wildcard navigation, and request presence includes uploaded files.
- `ed3c194`: global and route middleware use the typed asynchronous pipeline and preserve the HTTP exception boundary.
- `b7c750b`: soft-delete creation attempts use savepoints inside an active transaction. Failed listener writes and commit callbacks roll back while the returned model stays attached to its original executor.
- `4d46bb6`: the model's hidden and visible attributes are applied before casting in `attributesToArray()`. Class defaults and per-instance overrides preserve the underlying attribute values.
- `bb9d9fa`: the public HTTP entry and testing client resolve a shared typed kernel. `Application::handleRequest()` sends the response before termination drains request deferred work.
- `880b105`: the file session driver shares binary-safe entries across processes. Its explicit collection operation rechecks each entry under the write lock before removing it.
- `a79d6cd`: offset and cursor paginator defaults come from the current async request. `withQueryString()` keeps filters and excludes the paginator's own position key.
- `63f900a`: the HTTP kernel emits typed response and termination events. Application termination uses an ordered snapshot of its async callbacks after request-owned deferred work.
- `526b556`: request content negotiation exposes typed Accept, JSON, AJAX, and PJAX methods. Explicit `prefers()` calls retain zero-quality exclusions and the first offered type for open requests.
- `bc68f73`: each paginator exports its Laravel navigation fields with a typed item projection. JSON output uses the same metadata and projected items.
- `cd2b979`: explicit model array export includes cached relations, respects visibility before relation key conversion, and handles cycles without new database queries.
- `7746d2a`: Artisan and the console test helper share a typed console kernel over the existing command registry and preserve argument, output, status, and cleanup behavior.
- `5942912`: the server response trait exposes typed response metadata and fluent headers, cookies, and exception handling. Repeated headers preserve the primary value and encrypted cookies keep wire order.
- `12c5413`: the HTTP request pagination context remains active during response events, streaming, and termination. Separate kernel calls restore their own request context.
- `0aef661`: route exclusions resolve against the active alias and group registry and filter callables by identity. Remaining middleware retains its order and repetitions.
- Hakana analysis runs by default again with the pinned recursive case type support and focused fixes for the diagnostics it reports.
- Attached models accept nested typed labels in `load()` and `loadMissing()`. Common prefixes share a batch. `loadMissing()` traverses cached models and preserves cached values even when they are set while a query is pending.
- Route middleware priorities apply after alias and group expansion and route exclusions. Configuration can set the priority list or insert relative to existing entries. Sorting retains repeated callables and the relative order of unranked entries.
- Deferred providers advertise typed service keys and register on demand through application or container resolution. Cached instances bypass activation. Unresolved factory bindings allow the provider to register before the container selects a factory. Failed activation rolls back container and provider registrations, including nested activations. Side effects from user callbacks remain visible.
- `singleton()` and `apiSingleton()` register typed named routes immediately. They apply action filters, support optional creation and deletion, and use explicit paths that can include a parent parameter without an identifier for the singleton itself.
- Typed container callbacks observe freshly built services through `resolving()` and `afterResolving()`. Global callbacks run before the matching type callbacks in each phase. Singleton instances enter the cache before callbacks run. Failed deferred provider registration also restores the callback registries.
- `beforeResolving()` observes exact service keys, including cached lookups. Global callbacks run before exact-key callbacks. A needed deferred provider activates first, and before callbacks may install a binding before the container selects the instance or factory.
- A null singleton route path infers the URI from slash-separated prefixes and dotted resource names. Inferred parent placeholders use explicit parameter mappings. Slash prefixes affect the path, and the dotted resource name supplies the route name.
- Typed `HasOne::ofMany()` and generated `has_one_of_many` relations select one row per parent with a window query. Global scope predicates constrain the eligible rows. Null ordering values are excluded and the primary key breaks ties. Conditions added to the relation query filter the selected row. Eager loading uses the same selection in batches.
- Buffered client responses expose `collect()` as a Hack dict. JSON keys and list offsets are preserved, scalars occupy index zero, and null or missing values produce an empty dict. Path selection and decoding flags use the existing JSON accessor.
- Pending HTTP requests expose the typed verb helpers and fluent JSON, form, raw body, Accept and content type settings. Raw bytes are consumed per request and replayed across its retries. Paths are relative to the configured origin.
- `Response::fluent()` wraps decoded data in `Illuminate\Support\Fluent`. It reuses typed data-path and presence helpers, supports scoped copies and literal or dotted access, and serializes consecutive numeric keys as JSON lists.
- Ordinary resource and API resource routes infer paths from qualified names when given a null path. Parent placeholders use explicit mappings, and member routes use the configured leaf key or `id`.
- Pending resource and singleton registrations capture their route group and accept typed fluent action, name, parameter, middleware, exclusion, and constraint options. Explicit `register()` publishes the routes and returns the same objects on subsequent calls. Failed route loads roll back registration and permit retry.
- Shallow inferred resources keep collection actions nested and give member actions the leaf resource path and name. Typed route constraints apply to direct, resource, singleton, and fallback routes. `whereIn()` matches literal string and integer values, including backed Hack enums.
- `latestOfMany()` and `oldestOfMany()` default to the related primary key. With an explicit ranking column their tie-break uses the highest primary key. Scalar `ofMany(..., Direction::ASC)` uses the lowest primary key on ties.
- Typed `rebinding()` and `refresh()` notify listeners when eligible service bindings are replaced. A rebound selects one resolved value for its listeners. Replacements made by before-resolution hooks notify after the lookup selects its value.
- Model listeners and `fireModelEvent()` use `EventDecision` for early approval and veto. Null listener results continue propagation. Models can map lifecycle names to typed event factories and dispatchers. Empty custom results fall back to named listeners, and after-commit callbacks follow the model connection's ambient transaction.
- Applications expose a typed `Hacklar\ModelEvents` dispatcher for Eloquent lifecycle events. Named model listeners and custom events keep their dispatch order. HTTP, deferred and console work uses the current application's dispatcher, with async isolation between simultaneous applications and quiet branches. Standalone callers can scope work with `runWithModelEvents()`.
- `ofManyColumns()` accepts an ordered vector of typed ranking columns, each with its own direction. An omitted primary key breaks ties in descending order. A winning prefix with only null values for a required secondary rank yields no result.
- `HasOne` and `MorphOne` accept a synchronous typed predicate callback in `ofManyColumns()`. Its constraints run before rank selection, while filters on the relation query apply to the winner. The callback configures the shared candidates once.
- The HTTP kernel invokes typed terminable route middleware before global terminators after response delivery. It retains each request's selected middleware, route priority and exclusions through termination.
- Typed container decorators run before factory results are cached and before resolution callbacks. Extending a cached instance updates it immediately and triggers rebound listeners. Failed deferred provider registration restores queued decorators.
- `ObservedBy` discovers typed model observer providers in parent-first order and registers them once per concrete model. Explicit registrations run after discovered callbacks. An incompatible declaration leaves the model unbooted and its listener registry intact.
- The console registry dispatches typed `CommandStarting` and `CommandFinished` events for registered commands. Listeners see the original argument vector and chosen output. Completion reports usage failures, cancellation, and exceptions after deferred output drains. A successful process replacement transfers control to the new program before completion can run.
- `ScopedBy` discovers model and directly used trait scope providers in parent-first order. It installs declared scopes before model observers during construction. Failed registration restores the concrete model's scope registry. Declarative scopes participate in the existing scope removal APIs.
- `withRouting()` accepts compiled web and API loaders through typed configuration. The loaders run after provider boot, with API routes receiving a configurable prefix. Early listing and URL generation load pending routes. Failed files roll back their route-table changes and can retry without replaying files that already succeeded.
- Requests and `Fluent` share typed boolean, integer, float and clamp accessors. Numeric accessors support Laravel's loose conversion and strict validation, and strict boolean reads distinguish false from blank or invalid input.
- The container supports typed supertype aliases for service keys. Alias lookups use the canonical service's bindings and hooks, cyclic declarations fail before registration, and failed deferred providers restore the alias registry.
- `hasNamedScope()` recognizes inherited `<<Scope>>` declarations and the `scopeName` convention. `callNamedScope()` checks the declaration and concrete model and applies an explicit typed callback through the existing scope predicate grouping.
- `withRouting()` accepts a health path. Its asynchronous `HealthCheck::handle()` dispatches `DiagnosingHealth` and serves HTML or JSON. Diagnostic exceptions are reported and return 500, and debug mode passes them to the normal exception handler. The configured path is exempt from the application's optional maintenance response.
- `Validator::validated()` and `safe()` project paths from `field()` and enabled `sometimes()` rules after checking accumulated errors. Nested rules limit the projected fields inside the parent, and output retains explicit nulls and source indexes. `safe()` returns `ValidatedInput` with explicit `only()` and `except()` access, dotted reads and typed upload lookup.
- Validator rules can bail after an error on a single concrete field or stop before the next field following a failure. FormRequest can configure a fresh validator from custom request data with `validationData()` and `withValidator()`. Typed validation methods call `getValidatorInstance($request)` before adding eager field rules.
- Validator and FormRequest support typed post-validation callbacks. Explicit `passes()` and `fails()` start a fresh callback run from the eager rule errors. Error and output accessors reuse the result, and failed callbacks discard their partial messages so the validator can retry.
- Bulk query and relation updates use the query model's clock for an omitted writable update timestamp. They honor the current async timestamp suppression and preserve explicit values, including null.
- The container supports `scoped()` and `scopedIf()` bindings. `forgetScopedInstances()` starts a fresh scope for those bindings and their aliases. It retains factories and other cached services. Failed provider registration restores scope markers and cached values. Lifecycle owners call the reset explicitly.
- `withCommands()` and the `withRouting()` command option accept compiled route callbacks. The bound console kernel boots providers before loading commands. A failed file rolls back command registrations and can retry without replaying successful files. Artisan uses this path for `key:generate`.
- The Redis duration limiter waits asynchronously for a slot through `block()` and throws `LimiterTimeoutException` if the wait expires. `blockWith()` runs an async callback once after admission and returns its typed result.
- Validation exceptions accept explicit messages, status, response, redirect and error-bag settings. Configured FormRequest redirects render inside the controller middleware stack so the session persists the bag and encrypts its cookie normally.
- Generated single-row `upsert()` fills omitted optional timestamps. If the changes shape omits the update timestamp, the conflict uses the incoming column value from the database. Explicit values and timestamp suppression take precedence. Required insert fields retain their schema types.
- Generated queries expose batch `upsert()` with typed conflict and update fields. Models offer the same operation through `upsertMany()`. SQLite matches the supplied unique columns and MySQL uses the table indexes. Each batch shares one clock value for omitted automatic timestamps and uses encoded incoming values when updating on conflict.
- Requests, `Fluent`, and `ValidatedInput` expose `array()` and `collect()` as native Hack dict projections. A vector of keys uses the existing nested `only()` selection. Individual paths and unkeyed calls use the source's data accessor.
- Builder `touch()` writes the model's update timestamp to scoped rows, returning null when automatic timestamps are unavailable or an affected-row count when a write runs. An explicit writable string label selects a single timestamp column even during timestamp suppression.
- Configured browser validation redirects flash old input through the session. It preserves raw input precedence and indexes, excludes uploads and password fields, and supports additional dotted exclusions through `dontFlash()`. `Request::old()` reads it on the next request.
- `Request` exposes `flash()`, `flashOnly()`, `flashExcept()`, and `flush()`. Explicit selection uses raw input, preserves nulls and indexes, and removes uploads. Clearing old input preserves other session values. Numeric exclusion paths cover both the string key and its integer alias.
- Session middleware stores the URL and route name after a matched navigation GET. AJAX and prefetch keep the previous values, and accepted precognitive requests skip session persistence. The request URL helpers retain the original query string and use the effective HTTP authority when available. `passwordConfirmed()` records the current Unix timestamp in the session.
- Session stores expose their lifecycle, handler, cookie name, ID and CSRF token. The manager configures the cookie and PHP or JSON serialization. `EncryptedStore` authenticates stored data and reads previous application keys. Both serialization modes read existing plaintext formats. A JSON encoding error leaves the previous stored session intact.
- Sessions can block through a shared database or Redis lock. Route durations override the manager defaults. The lock covers both loading and saving, and a zero wait fails immediately on a held lock.
- Session middleware honors cookie scope, SameSite, partitioning, and optional persistent expiration. The configured collection lottery can clean expired database, file and array entries. Without a configured driver, the middleware passes through.
- The cookie session driver delivers an authenticated and encrypted payload alongside the session ID. It binds a fresh handler to each request, reads previous encryption keys, and expires the previous payload when regeneration destroys the old session.
- The session manager supplies database and named Redis drivers through the container. Cache-backed handlers also accept a typed cache store and keep cache-backed data under session keys. The Redis transport preserves existing keys and payload bytes.
- The database session driver accepts a named primary connection and table. Applications can enable `last_activity`, user ID, client IP, and UTF-8 user agent storage through the request-bound handler. It reads the final request identity at save time and keeps independent metadata for simultaneous requests. The example adds the nullable columns in migration `051_session_metadata`.
- Request-scoped `Redirector` supports back, guest, and intended redirects. Back navigation uses a same-origin referrer or session history. Intended URLs are consumed once, and browser sign-in can read existing `auth.intended` sessions while writing Laravel's `url.intended` key for new requests.
- Requests, `Fluent`, and `ValidatedInput` expose `date()` with a typed optional format and timezone. It uses native immutable dates, returns null for blank or missing data, and reports parse failures with `InvalidArgumentException`.
- Requests, `Fluent`, and `ValidatedInput` accept Hack enum pointers in `enum()` and `enums()`. Coercion applies to integers and strings. Enum collections preserve sparse keys, and `str()` and `string()` return native strings. Scalar enum and string defaults may be lazy.
- Generated polymorphic parent, reverse, and pivot labels support eager and lazy loading. Parent relations batch by discriminator and key. A typed `morphWith()` selector picks related models for a nested load, and array export traverses the underlying models with cycle protection.
- Generated `MorphTo` objects query the typed target with per-alias constraints and cache explicit association changes. A nullable pair can be dissociated. The existing direct async lookup and batch labels use the same reference reader.
- Generated reverse `MorphOne` and `MorphMany` objects keep the discriminator and parent key on scoped reads. Typed `make`, `create`, and `save` set both foreign attributes, and persisted operations use the ordinary model lifecycle.
- `MorphOne` uses discriminator-aware one-of-many ranking, including after `MorphMany::one()`. Equal foreign keys in other morph types cannot displace a candidate.
- Scope extensions install typed query-local macros, delete actions, and after-query callbacks. Model queries and paginators run the result callbacks after eager loading.
- Simple offset and cursor paginators expose previous and next controls through `links()` and `render()`. All paginator types accept typed XHP views with separate defaults for numbered and simple controls.
- Typed polymorphic eager loads project per-target counts through `morphWithCount()`. Plain, nested, and counted selections share the relation cache and one query per target batch.
- Typed `MorphTo` labels accept per-target `constrain()` callbacks in eager plans. A constrained target query is configured once per alias, then cloned for key batches. The same plan can include counts and nested relations, and a filtered target caches null.
- Routes and pending resources support typed model-binding callbacks, explicit child scope and key fields, original URL parameters, and missing handlers. Shallow member routes resolve their standalone child.
- Inline route parameters such as `{post:slug}` and `{post:slug?}` set binding fields through `RouteUri`. Matching, constraints, route listing and named URL generation use the normalized parameter name.
- Typed resource and singleton controllers resolve through the container when their action runs. Action adapters receive the bound request, and controller middleware uses the existing route middleware pipeline.
- Controller groups accept typed named actions and restore their enclosing controller after nested registration. Static controller middleware supports action filters and runs through the usual alias, exclusion, and priority rules.
- Invokable controller adapters call a typed `invoke(Request)` method and list the action as `Class@__invoke`. Bulk resource and singleton registration reuses existing route options and offers the matching API variants.
- Model export supports bound accessors and typed `Appends` declarations on classes and traits. Visibility is applied before reading values. Accessors can override a stored field's export cast, and generated property reads and writes continue to use typed schema values.
- Models can replace or suppress the dispatcher for an async callback. Concurrent requests retain their application dispatcher. Named model callbacks can be removed for selected phases.
- Opt-in precognitive requests run route binding, authorization and FormRequest validation before skipping the action. The field-selection header supports concrete paths and wildcards. Successful previews leave stored sessions intact.
- HTTP and Artisan bootstrap discover providers from typed package definitions. An application-local manifest orders framework, package, and application providers and advertises the service keys of deferrable providers. A first lookup can resolve an alias installed by its provider.
- `withProviderManifestCache()` optionally persists the configured provider manifest as versioned JSON. Warm bootstrap reuses the configured class handles and validates the cached service and event names. A changed provider order or invalid file triggers a rebuild. Clear the cache when a deployment changes advertised metadata without changing the provider list.
- The typed `MaintenanceMode` contract provides per-application in-memory state and an opt-in atomic file driver. The HTTP gate keeps health routes and path exclusions open and supports a pre-rendered template, local redirects, status and retry metadata, and Laravel's expiring bypass-cookie format. The existing example marker and command path stay compatible.
- Maintenance drivers use an awaitable contract. `CacheBasedMaintenanceMode` shares the typed options through an injected store using Laravel's default cache key. HTTP requests and worker polling can use the same app state.
- Foundation Artisan registers canonical `down` and `up` for the configured maintenance driver. `down` persists the seven Laravel payload fields and can pre-render through a typed HTML callback. The commands emit maintenance events after successful state changes, and repeating `up` while live succeeds without firing a second event.
- HTTP client `asMultipart()` and `attach()` compose fields and caller-owned read handles through the normal verbs and `open()`. The same encoded bytes and boundary are used for each retry, and reading attachments counts against the total timeout. `open()` still streams the response.
- Deferrable providers can advertise typed event triggers through `when()`. Activation follows listener registration order within the application. Failed activation restores deferred provider bindings and dispatcher registrations, and can be retried.
- Generated relationship labels support count, existence, min, max, sum, and average projections with typed constraints and aliases. SQL pagination keeps the parent rows and ordering. Attached models expose projected values through `getAggregate()` and array export, and reloads clear them. The existing row hydrators still handle ordinary reads.
- Attached models can call `touchQuietly()` to apply their clock and refresh the row through the existing whole-row save. Model events stay suppressed for the operation, and database failures propagate.
- `queue:work --stop-when-empty-for=SECONDS` stops an idle worker after the configured time since its last completed delivery or startup. The worker reports `QueueEmptyFor`, and a restart signal takes precedence when both conditions occur on the same poll.
- Queue daemons support a memory threshold, forced processing during maintenance, and rest intervals between completed waves. Memory, restart, empty, run time, and delivery limits follow Laravel's precedence once concurrent work has settled. Memory-limit stops report `MaxMemoryExceeded` with exit status 12 through Artisan.
- `Worker::runNextJob()` runs one delivery in queue order. Artisan uses it for `queue:work --once` and waits for the idle interval when no job is available. Daemons dispatch `Looping` before reserving work and accept an `EventDecision` veto for that cycle.
- `QueueManager` manages permanent, timed, and global pauses. The worker and Artisan commands read the same state, and typed pause events follow successful writes or transaction commits. Existing permanent pause keys stay valid. Timed pauses use a separate durable deadline and require updated workers.
- `Dispatcher::bulk()` executes direct commands and groups queued commands by connection and lane. `dispatchAfterResponse()` uses one-shot request or Artisan callbacks. HTTP drains queued bus callbacks after application termination, including commands registered during termination.

All seven CI jobs passed on `539e3f1` with Hakana analysis enabled. Check the latest commit’s Actions run for validation after toolchain and parity updates.

## Source audit

The reference is `laravel/framework` commit `3d734d9102aa3794a3f4dd429e60fcfdca23712a`.

- `laravel-parity.json` maps 211 core declarations and pins the upstream snapshot checksum.
- `laravel-parity-upstream.json` records 328 verified PHP source files, method signatures, documentation, declaring origins and Git blob hashes. These include the dependencies needed for the mapped classes.
- `laravel-parity-baseline.json` records **13,053 unresolved structural findings**. The new Artisan command mappings expose Laravel's inherited console command and Symfony dependencies. The baseline also covers forwarded builder differences and typed maintenance, controller, and session signatures.
- `--check` fails on new/changed findings, stale baseline entries, source correspondence errors and snapshot tampering. `--strict` currently fails because parity debt remains. Neither certifies behavioral parity.
- `--report --class CLASS` includes the expected/actual signatures and their source origins. External dependencies and unresolved dynamic behavior remain visible.
- Grouped imports resolve aliases in inheritance, trait origins and signatures. Fully qualified references and quoted shape keys retain their meaning when an import uses the same name.
- The audit compares enum backing types, case names, and declared values. All nine `WorkerStopReason` cases match the pinned source. The PHP `description()` method remains a finding.
- PHP's native lexer is used only when refreshing the snapshot. The ordinary audit is offline Python. The development tokenizer is deliberately excluded from Hakana because it is PHP, not application Hack.

```sh
bin/laravel-parity --check
bin/laravel-parity --report --class 'Illuminate\Database\Eloquent\Model'
bin/laravel-parity --strict
bin/laravel-parity --refresh-upstream /path/to/pinned/framework
# After reviewing resolved or changed findings:
bin/laravel-parity --write-baseline
```

The snapshot refresh verifies the upstream checkout revision. A connector-materialized checkout can instead supply `--source-index` with the pinned revision and official Git blob hashes. Normal audits use the checked-in snapshot and run offline.

Type normalization recognizes some Hack container/async/callable idioms. It is deliberately coarse and does not prove callback semantics, container element compatibility, dynamic macros or behavior. Continue adding source-level and runtime comparisons instead of baselining away regressions.

## Next work

1. Implement remaining casts, mutators and accessor caching. Port the remaining one-of-many and relation APIs and bundled pagination themes. Complete Laravel’s model identifier, collection and relation restoration semantics.
2. Continue HTTP client construction, stream and PSR access, cookie metadata and remaining `Fluent` accessors. Encryption still needs closure signing, framework aliases, and the remaining encrypted-cookie middleware APIs. Rate limiting still needs route middleware string configuration and remaining trait APIs. Sessions still need additional backend integrations.
3. Extend console class discovery, command input and event controls. Port maintenance driver selection and early pre-rendered responses, the remaining container API, validation and FormRequest, and guard and provider contracts. Continue routing with additional route group attributes.
4. Port the remaining queue transport, worker and bus contracts. Workflow driver registration lives in the extension package, and the transport and worker APIs around it still differ.
5. Review the other mapped services, contracts and fakes. The audit reports their missing methods and signatures. Keep non-Laravel functionality in the extension package.

## Checks and runtime

```sh
make check-format check-hakana test-models
make check-hh HH_BIN=../hhvm/hphp/hack/src/target/release/hh
```

`test-models` includes 18 generator tests and 19 audit regression tests. Native Hack runs the shared negative fixtures plus seven native-only fixtures. Hakana runs the shared fixtures. `hakana.json` ignores `StrictObjectEquality` in tests and `UnusedPublicOrProtectedMethod` in generated models and generated test fixtures. `.github/workflows/verify.yml` pins `24a1030a404722dcd545ba095a05ba758f58d634` for recursive case types and method `where` constraints inside closures.

HHVM CI uses the v6 image pinned by digest in `ci/hhvm-image`. There are seven jobs: SQLite/CLI, MySQL, HTTP, Redis, native Hack, Hakana and WebSocket gateways. The local Lima runtime is described in sibling `../hhvm`; its launcher is `/Users/matthewbrown/.local/share/hhvm-arm-bench/lima/bin/limactl`, VM `hhvm-arm-bench`. The VM is reachable in the desktop session. Its cached HHVM image has a different revision, so use Actions for pinned runtime validation.

## Checkout state

The Eloquent read checkpoint started from a clean `main` at `ea5d30c`, with the audit baseline, manifest and snapshot already committed. Review status before synchronizing.
