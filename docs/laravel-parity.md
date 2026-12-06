# PHP Laravel parity migration

The PHP framework is the behavioral and naming reference. The approved material differences are SQL drivers (native async MySQL, PDO SQLite, no PostgreSQL), XHP views, and typed getters and setters in place of PHP Eloquent's dynamic property access, retaining instance persistence. Components without an upstream counterpart belong in `packages/larahack-extensions`.

The reference is `laravel/framework` commit `3d734d9102aa3794a3f4dd429e60fcfdca23712a`. `laravel-parity.json` pairs 73 current declarations with their PHP source paths and inventories their upstream methods. `bin/laravel-parity --check` verifies those paths and declarations. `--report` includes exact upstream links, public method names requiring review, and imports from the extension package. Its method comparison uses direct PHP declarations, so inherited, trait and forwarded methods require manual review.

## Changes implemented

- Canonical `src/Illuminate` paths, namespaces and class names for the mapped framework classes; generators and callers use those names directly.
- 140 custom feature and runtime helper files moved into the extension package. Build, format and development watch targets include it.
- Routing respects the requested method and registration order before returning 405. Automatic OPTIONS uses status 200 and registered allowed methods.
- Request input merges query values with the selected body source, retains query arrays, and uses PHP-style JSON decoding behavior.
- Validation accepts numeric strings, skips ordinary rules for absent optional fields, measures text in characters, and accepts general calendar date formats.
- Service rebinding discards cached singleton instances. Broadcast failures stop ordinary listener dispatch.
- Transactions admit ordinary calls on the same connection through an async-local scope, nest using savepoints, allow caught statement errors to commit, and support concurrency retry attempts.
- Query builders mutate in place; existing independent branches use explicit clones. Unfiltered model writes are allowed. Common query method names now use `where`, `whereBetween`, `whereLike` and `lockForUpdate`.
- Cache values accept general values; nonpositive TTLs delete values; missing database counters return false. Cache reads support defaults, writes and deletion return success, and pull uses get followed by forget.
- Sessions age flash data on save, use last-writer-wins snapshots, retain the previous session on default regeneration, and support explicit destruction.
- Bcrypt uses the upstream hashing contract and abstract hasher, with constructor and per-call options, optional byte limits, algorithm verification, metadata, configuration verification and fluent rounds. Account configuration lives in the extension package.
- Generated writable models hold private attributes and their connection, with typed getters/setters, instance persistence, dirty tracking, lifecycle stages, primary-key changes, encrypted values and primary-backed refresh. `find` and `create` return model instances. The legacy transactional record service lives in the extension package.
- Missing queued models fail by default. Rate limit windows begin at the first hit. Single-server schedule claims require opt-in.

## Remaining parity work

This is an initial migration, not a completed PHP-compatible framework.

- Public methods and signatures still differ in mapped classes. The audit reports these for review; moving or renaming a class does not certify its implementation.
- Generated writable models now extend the canonical instance `Model`, with private attributes, typed `getAttribute`/`setAttribute`, attached connections, instance persistence, dirty tracking, refresh and lifecycle stages. `find` and `create` return models. Query `get`/`first`, relationships and queue payloads still use row shapes; those need migration to attached models. The full PHP observer/dispatcher API, timestamp handling and remaining casts still need implementation.
- Application bootstrapping, routing helpers, validation rule factories, and parts of the session/authentication APIs still use custom interfaces. These need the corresponding Laravel builders, route objects, validation API and middleware contracts.
- Queue transport, worker, bus and workflow responsibilities still need to be separated. The extension package currently contains the combined legacy job implementation.
- Framework code still imports extension types and runtime bridges. Physical package separation is complete; dependency separation is not. The audit lists those imports explicitly.
- HTTP retries and deadlines, hashing drivers, encryption serialization defaults, and remaining service APIs need further source-level and runtime parity checks.
- The extension package's workflow and other custom APIs deliberately make no PHP Laravel compatibility claim.
- The old transactional record service is now `Lara\RecordRepository` in the extension package. Its generated `*Records` wrappers remain available to existing extension callers.

## Verification

All seven [CI jobs for `99f2789`](https://github.com/muglug/larahack/actions/runs/47674519010) passed: HHVM SQLite/CLI, MySQL, HTTP, Redis, native Hack types, Hakana, and WebSocket gateways. These include attached model persistence, encrypted attributes, lifecycle ordering, partial writes, original-key updates and primary reads with a lagging replica.

`make check-format check-hakana test-models` also passes locally, covering all 14 negative type fixtures, generated-file drift and 10 generator tests. The native `hh` checker and all 14 negative fixtures pass using the sibling HHVM checkout. Runtime checks use the pinned HHVM CI container because this session cannot connect to the local Lima SSH/socket endpoint. These checks cover the implemented surface and selected regressions, not complete framework parity.
