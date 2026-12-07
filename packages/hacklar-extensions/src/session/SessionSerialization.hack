namespace Hacklar;

use type Illuminate\Http\Request;

enum SessionSerialization: string {
    PHP = 'php';
    JSON = 'json';
}

type SessionUserIdResolver = (function(Request): ?arraykey);

// The session cookie's scope and attributes, from Laravel's session.path,
// domain, secure, http_only, same_site and partitioned settings.
type SessionCookieOptions = shape(
    ?'path' => string,
    ?'domain' => string,
    ?'secure' => bool,
    ?'http_only' => bool,
    ?'same_site' => ?string,
    ?'partitioned' => bool,
);

type SessionConfig = shape(
    // Minutes a session lives without activity (Laravel's session.lifetime).
    ?'lifetime' => int,
    // The file driver's directory (Laravel's session.files).
    ?'files' => string,
    ?'cookie' => string,
    ?'serialization' => SessionSerialization,
    ?'encrypt' => bool,
    ?'redis_connection' => string,
    // Laravel's session.store: the cache store cache-based drivers use.
    ?'store' => ?string,
    ?'database_connection' => string,
    ?'database_table' => string,
    ?'database_metadata' => bool,
    ?'database_user_id' => SessionUserIdResolver,
    ?'cookie_options' => SessionCookieOptions,
    ?'expire_on_close' => bool,
    ?'lottery' => (int, int),
    ?'block' => bool,
    ?'block_store' => ?string,
    ?'block_lock_seconds' => int,
    ?'block_wait_seconds' => int,
);
