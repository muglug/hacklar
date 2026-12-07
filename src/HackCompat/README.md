# HackCompat

`src/HackCompat` holds `HackCompat\…` declarations that only exist in the Hack version and are meant to stay that way. They support the typed adaptations of Laravel. `types.hack` defines the shared aliases: `Scalar`, `RawRow`, `QueryResult`, `SqlLiteral`, `Page`, `Migration`, `Handler`, `Middleware` and `MiddlewareEntry`. `Database\ReportQuery` covers reports that join several tables, and `Database\DatePart` is used by the typed query builder's date-based wheres.

How this differs from the other folders:

- `src/Illuminate` holds classes that mirror `laravel/framework`, at the PHP path. The parity audit compares each one with its PHP declaration.
- `src/Laravel` holds features from Laravel Go/Rust that the framework lacks, under `Laravel\<Package>`.
- `src/HackCompat` holds Hack-only APIs that are not expected to move. The audit does not compare them, and nothing here waits on a port.
- `packages/hacklar-extensions` (the `Hacklar` namespace) is transitional. It holds runtime bridges and helpers for areas whose framework port is still in progress, and its files may move to `src/Illuminate`, `src/Laravel` or here.

Files follow the `src` rule: one class, interface, trait or enum per file. Type aliases may share the file of the declaration that uses them.
