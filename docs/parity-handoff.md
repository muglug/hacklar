# Behavioral parity handoff

The user wants continued PHP Laravel behavioral parity, with canonical file, folder, class and method names so comparisons are auditable. Commit and push tested checkpoints. Do not interpret a green regression suite or a clean naming check as completed parity.

Approved adaptations are native asynchronous MySQL, PDO SQLite, no PostgreSQL, XHP views, and typed model attribute access in place of PHP magic properties. Respect Hack/HHVM types and asynchronous I/O. Components without a PHP counterpart belong in `packages/larahack-extensions`.

## Completed checkpoints

- `db95496`: model-owned state uses `Hakana\Immutable`, with narrow suppressions inside framework mutators. `fill`, `setAttribute`, `save`, `update`, `refresh`, and deletion retain the same object. Aliases see changes; explicit clones retain independent value snapshots. Do not change save/update to return replacement models. No per-field accessors are generated.
- `131bcd8`: encryption contracts, constructor/key management, PHP-compatible serialization defaults and explicit string methods; session dotted lookup/write/removal, defaults and pull; canonical cache-backed rate-limit counters and callback gating. The old quota/token-bucket API is now `Lara\RateLimiter` in the extension package. Existing encrypted storage uses string methods to preserve its wire format.
- `6897c90`: pending-request configuration mutates in place. Retry arguments, callbacks, delay arrays/functions, POST replay, HTTP-error eligibility and response-exception defaults follow the pinned PHP implementation. Automatic Retry-After delays and the unkeyed-POST replay restriction were removed. Transport failures still throw.
- The audit checkpoint delivered with this file replaces direct method-name lists with source-backed declarations, inheritance, traits/aliases, documented methods, explicit Eloquent forwarding and signature comparisons. See the next section.

All seven CI jobs passed for each of the first three checkpoints. The audit checkpoint has its own verification run; inspect the latest commit's Actions status when resuming.

## Source audit

The reference is `laravel/framework` commit `3d734d9102aa3794a3f4dd429e60fcfdca23712a`.

- `laravel-parity.json` maps 78 core declarations and pins the upstream snapshot checksum.
- `laravel-parity-upstream.json` records 189 verified PHP source files, method signatures, documentation, declaring origins and Git blob hashes. These include the dependencies needed for the mapped classes.
- `laravel-parity-baseline.json` records **6,195 unresolved structural findings** at this checkpoint. They are review items, including repeated inherited APIs and type adaptations, rather than 6,195 independently confirmed behavioral bugs. They are not approved exceptions.
- `--check` fails on new/changed findings, stale baseline entries, source correspondence errors and snapshot tampering. `--strict` currently fails because parity debt remains. Neither certifies behavioral parity.
- `--report --class CLASS` includes the expected/actual signatures and their source origins. External dependencies and unresolved dynamic behavior remain visible.
- PHP's native lexer is used only when refreshing the snapshot. The ordinary audit is offline Python. The development tokenizer is deliberately excluded from Hakana because it is PHP, not application Hack.

```sh
bin/laravel-parity --check
bin/laravel-parity --report --class 'Illuminate\Database\Eloquent\Model'
bin/laravel-parity --strict
bin/laravel-parity --refresh-upstream /path/to/pinned/framework
# After reviewing resolved or changed findings:
bin/laravel-parity --write-baseline
```

The snapshot refresh verifies the upstream checkout revision. A connector-materialized checkout can instead supply `--source-index` with the pinned revision and official Git blob hashes. Local intermediate copies used for this checkpoint were in `/tmp/larahack-php-upstream` and `/tmp/larahack-upstream-index.json`; they are reproducible and are not required for normal audits.

Type normalization recognizes some Hack container/async/callable idioms. It is deliberately coarse and does not prove callback semantics, container element compatibility, dynamic macros or behavior. Continue adding source-level and runtime comparisons instead of baselining away regressions.

## Next work

1. Eloquent `get`/`first`, pagination, relationships and queued model payloads still expose row shapes. `find`, `create` and `getModels` already return attached models. Make ordinary reads consistently return models; preserve legacy shape consumers through explicit extension adapters. No read migration has been started after the audit checkpoint.
2. Implement the remaining model traits and contracts: automatic timestamps, assignment guarding, observer/dispatcher registration, scopes, soft deletes, remaining casts/accessors and attached relationship APIs.
3. Finish the four recently corrected areas rather than assuming their entire classes are ported. HTTP responses are still `Lara\ClientResponse` shapes; construction and several convenience APIs are custom. Encryption still has custom configuration/cookie/rotation helpers in core and lacks some canonical protected helpers. The core limiter still needs named limiters and remaining trait APIs. Session construction, handlers, cookies, serialization/flash representation and `save(response)` remain custom; nested removal through vec children and dotted flash keys need further work.
4. Port `ApplicationBuilder`, kernel/provider bootstrapping, the remaining container API, actual `Route` objects, route grouping/resource APIs, validation/FormRequest and guard/provider contracts.
5. Separate queue transport, worker and bus responsibilities from custom workflows. `QueueManager` still exposes workflow registration methods, and the transport/worker APIs remain custom.
6. Review the other mapped services, contracts and fakes. The audit reports their missing methods and signatures. Keep non-Laravel functionality in the extension package.

## Checks and runtime

```sh
make check-format check-hakana test-models
make check-hh HH_BIN=../hhvm/hphp/hack/src/target/release/hh
```

`test-models` includes 10 generator tests and 13 audit regression tests. Native Hack runs 13 shared plus three native-only negative fixtures. Hakana runs the shared fixtures plus four immutability fixtures. The checker revision is pinned in `.github/workflows/verify.yml`.

HHVM CI uses the v6 image pinned by digest in `ci/hhvm-image`. There are seven jobs: SQLite/CLI, MySQL, HTTP, Redis, native Hack, Hakana and WebSocket gateways. The local Lima runtime is described in sibling `../hhvm`; its launcher is `/Users/matthewbrown/.local/share/hhvm-arm-bench/lima/bin/limactl`, VM `hhvm-arm-bench`. This workspace session could not access its SSH/socket endpoints, so runtime validation used CI.

## Checkout state

Commits were pushed through the connected GitHub API because local Git metadata was exposed read-only. The checkout later synced to `6897c90`, producing stash conflicts in the two audit files. Their working-tree contents were resolved and checked; the local index may still mark `bin/laravel-parity` and `laravel-parity.json` as unmerged until staged in the new Codex session. Review status before synchronizing. Preserve the audit checkpoint and any user changes; do not discard the snapshot, baseline or resolved files to clear the index.
