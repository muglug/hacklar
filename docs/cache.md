# Cache, Redis and locks

## Redis

Set `CACHE_STORE=redis` or `QUEUE_CONNECTION=redis` independently. Both default to the SQL database. Configure `REDIS_HOST`, `REDIS_PORT`, `REDIS_DB`, and an application-specific `REDIS_PREFIX`. Set `REDIS_PASSWORD` for authentication and optionally `REDIS_USERNAME` for ACL authentication. Use `Redis::request` for commands with array replies. `pipeline` sends a group over one connection and returns replies in command order. Set its transaction argument to true for MULTI/EXEC. Named connections are available through `App\redisConnections()`. Use `REDIS_URL` for an authenticated TCP or Unix socket connection, `REDIS_CACHE_URL` for a separate cache, or `REDIS_CLUSTER` and `REDIS_CACHE_CLUSTER` for comma-separated cluster seeds. Cluster transactions require a single hash slot. Use `publish` and `subscribe` for Pub/Sub and `dedicated` for blocking operations. Subscriber reconnection resumes future messages.

Use `rediss://` for verified Redis TLS. Install OpenSSL 3 on the application host. Each TLS connection opens an OpenSSL subprocess that verifies the peer hostname or IP against its certificate. To use a private certificate authority, set `ca_file` in the connection URL to the encoded absolute path of its CA file. Use matching TLS settings on cluster seeds so redirected connections can verify each node.

`App\cache($db)` returns the configured cache. Redis values preserve binary contents and expire on the server. Construct `new Illuminate\Cache\Lock(App\redis(), $name, $seconds)` for a Redis lock, then call `acquire`, `get` or `block`. The owner check and release run atomically. Workflow steps that write the example's SQL cache continue to participate in their SQL transaction.

## Cache operations

SQL and Redis caches support read-through with `remember`, add-if-absent with `add`, atomic retrieval and deletion with `pull`, and signed counter updates with `increment`. A counter keeps its original expiration across increments. A separate worker can restore a lease using its owner token and renew it with `refresh`.

Set `CACHE_STORE=failover` to try Redis first and SQL when an operation raises an exception. A healthy store's miss is returned directly. Use one shared backend when all clients must agree on a counter or lock during outages. `$cache->memo()` shares in-flight reads, including misses, for the lifetime of the memoized instance. Writes through that instance invalidate its local result. `Repository::flexible` serves a fresh value, returns stale data while scheduling a refresh on the deferred-callback collection it is given (such as `$request->deferred`), or rebuilds synchronously after expiry.

## Database locks

The database-backed `CacheLock` returns an owner-specific lease or null on contention. Release the lease in a finally block.

[Back to the documentation index](README.md)
