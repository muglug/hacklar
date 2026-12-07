# Maintenance mode

Use `await $app->maintenanceMode()->activate(shape(...))` or `await $app->maintenanceMode()->deactivate()` to change the application's maintenance state. The default driver keeps state in memory. Pass `new FileBasedMaintenanceMode($directory)` to `withMaintenanceMode()` to write `down` atomically in an existing directory, or pass `new CacheBasedMaintenanceMode($store)` to share state through a cache store. The cache driver uses `illuminate:foundation:down` by default. Workers can poll the same state with a callback that returns `$app->isDownForMaintenance()`.

Paths and `*` patterns configured in the builder or stored with the payload stay available. A maintenance payload can set a status, retry and refresh headers, a local redirect, a pre-rendered HTML template, and a secret path that issues an expiring `laravel_maintenance` bypass cookie. Configured health routes stay available with either maintenance API.

The default Foundation Artisan console provides `down` and `up`. Configure a file or cache driver to carry state between CLI and HTTP processes. `down` accepts `--retry`, `--refresh`, `--redirect`, `--status`, `--secret`, and `--with-secret`. Register a `Hacklar\MaintenanceModeView` service to resolve `--render=VIEW` to HTML. The commands dispatch `MaintenanceModeEnabled` and `MaintenanceModeDisabled` through the application's `Hacklar\MaintenanceModeEvents` dispatcher after the state change.

Run `down [RETRY_SECONDS]` to return HTTP 503 before opening the database. When supplied, a positive interval sets the Retry-After header. Queue workers pause between jobs and scheduled dispatch pauses until `up` restores service. Both commands work during a database outage. Set `MAINTENANCE_DIRECTORY` to an existing private directory writable by the operator and readable by all serving and worker processes. The example defaults to its application directory.

[Back to the documentation index](README.md)
