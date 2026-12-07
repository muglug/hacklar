# Sessions and cookies

## Using the session

Attach `StartSession::handle` as route middleware to use `$request->session`. The directory uses it to show a confirmation on the first page after a successful browser submission. `flash` makes a value available for the next session-enabled request. `regenerate` rotates the cookie and CSRF token while retaining data. `migrate` rotates the cookie and preserves the token. `invalidate` rotates the cookie and clears the stored values.

Use `put` with a dictionary to apply several dotted values at once. `exists` includes keys whose value is null, while `has` and `hasAny` check for non-null values. `remember` runs its callback when the current value is missing or null. `flashInput` stores submitted values for the next request, where `getOldInput` reads a dotted value or the whole input.

Sessions save their request snapshot, so the last concurrent writer wins. Flash data ages when saving. `regenerate()` retains the old session by default, `await regenerate(true)` destroys it at once, and `await invalidate()` clears data and destroys the old session. Session IDs are 40 alphanumeric characters. The browser receives an opaque secure, HTTP-only cookie. Account authentication and password-reset revocation continue to use the SQL identity store.

`StartSession` saves the previous URL and route name after a matched GET. AJAX and prefetch leave the previous navigation alone. Accepted precognitive requests skip session persistence. `Request::fullUrl()` preserves the original query spelling and order and uses a relative path when the request lacks a valid HTTP authority.

Construct `Redirector` with the current request to use `back()`, `guest()`, and `intended()`. Back navigation prefers a same-origin referrer, then session history. Redirects use local paths, with origin checks based on the effective request host and scheme. `guest()` saves an intended destination and `intended()` consumes it on the next redirect.

## Drivers

`SESSION_DRIVER` defaults to `database` and also accepts `redis`, `file`, `array`, `cookie`, and `null`. Set `SESSION_LIFETIME` in minutes (default 120). Run migrations for the SQL store, which uses Laravel's sessions columns. Array sessions retain data for the lifetime of one application instance. The null driver discards it. Use `SessionManager::extend()` to register another `HackCompat\Session\SessionHandlerInterface` factory. A custom handler can implement `HackCompat\Session\RequestAwareSessionHandler` to return a request-bound instance.

After running the example migrations, set `SESSION_DATABASE_METADATA=true` to record `user_id`, `ip_address`, and `user_agent` alongside the payload and `last_activity`. A custom `SessionManager` can select a named database connection and table with `database_connection` and `database_table`. Enable the columns with `database_metadata` and supply `database_user_id` to resolve the application's typed user ID from the request. The default uses the authenticated request principal.

Set `SESSION_COOKIE` to customize the secure cookie name. `SESSION_SERIALIZATION` defaults to `php` and accepts `json` for JSON-encodable session values. Both serializers can read existing PHP and JSON sessions. Set `SESSION_ENCRYPT=true` to authenticate and encrypt stored values using `APP_KEY`. Keep earlier keys in `APP_PREVIOUS_KEYS` when rotating the encryption key. Enabling encryption starts a fresh session for anyone with previously unencrypted session data.

The cookie driver keeps the payload in a second cookie encrypted with `APP_KEY`. Reserve the `hacklar_session_` cookie prefix for this driver. The example skips a second encryption layer for those payload cookies when `ENCRYPT_COOKIES` is enabled. Cookie-backed payloads must fit in a 4 KiB cookie and remain valid until their authenticated expiration. Choose a server-side driver for blocking or revocation of stored session data.

The Redis session driver resolves the named `SESSION_REDIS_CONNECTION`, which defaults to `default`. For a custom cache-backed session driver, pass an `Illuminate\Contracts\Cache\Store` and the lifetime in minutes to `CacheBasedSessionHandler` and register its factory through `SessionManager::extend()`.

For `SESSION_DRIVER=file`, set `SESSION_DIRECTORY` to an existing readable and writable directory outside the public root. Restrict access to the application account or its trusted service group. Each session is a file named by its ID and expires by modification time. Separate workers share the files and can reopen existing sessions. Call `FileSessionHandler::gc($lifetime)` from a scheduled task or opt into request-time collection with `SESSION_GC_CHANCES` and `SESSION_GC_OUT_OF`. The lottery applies to file, database and array sessions. The default zero chances leaves scheduled collection and backend TTLs in effect.

For in-memory sessions, pass an `Illuminate\Session\ArraySessionHandler` to `StartSession` and reuse that handler across requests. Pass `Illuminate\Session\NullSessionHandler` to keep session data only for the current request.

## Cookie settings

Set `SESSION_EXPIRE_ON_CLOSE=false` to keep the browser cookie for `SESSION_LIFETIME` minutes. Configure scope with `SESSION_PATH` and `SESSION_DOMAIN`, and behavior with `SESSION_SECURE_COOKIE`, `SESSION_HTTP_ONLY`, `SESSION_SAME_SITE`, and `SESSION_PARTITIONED_COOKIE`. A blank SameSite setting omits the attribute. The default `__Host-` name requires HTTPS, the root path, and an empty domain.

## Session blocking

Use `->block($lockSeconds, $waitSeconds)` on routes running `StartSession` as route middleware to serialize requests that carry the same session cookie. Set `SESSION_BLOCK=true` to apply blocking throughout the session middleware. The default lease and wait are both ten seconds. Override them with `SESSION_BLOCK_LOCK_SECONDS` and `SESSION_BLOCK_WAIT_SECONDS`. Choose a shared `SESSION_BLOCK_STORE` of `database` or `redis` across workers. When unset, it uses `CACHE_STORE`. Choose an explicit lock store when the cache uses failover. A zero wait makes one acquisition attempt. Exhausting the wait throws `Illuminate\Contracts\Cache\LockTimeoutException`. Set the lease long enough to cover the request, including its session write.

## Encrypted cookies

With a configured `APP_KEY`, enable `ENCRYPT_COOKIES=1` to encrypt browser cookies on the example's HTTP routes. The middleware authenticates each cookie name, accepts previous encryption keys, and drops invalid cookies on receipt. Existing plaintext cookies need to be reissued when enabling it. List names that must remain readable by the browser in `COOKIE_ENCRYPT_EXCEPT`. `Cookies::set` and `Cookies::forget` support secure, HTTP-only cookies with path, domain, SameSite, and expiry options.

[Back to the documentation index](README.md)
