namespace Hacklar;

use type Illuminate\Http\Request;

enum SessionSerialization: string {
    PHP = 'php';
    JSON = 'json';
}

type SessionUserIdResolver = (function(Request): ?arraykey);

type SessionConfig = shape(
    ?'cookie' => string,
    ?'serialization' => SessionSerialization,
    ?'encrypt' => bool,
    ?'redis_connection' => string,
    ?'database_connection' => string,
    ?'database_table' => string,
    ?'database_metadata' => bool,
    ?'database_user_id' => SessionUserIdResolver,
    ?'cookie_options' => CookieOptions,
    ?'expire_on_close' => bool,
    ?'lottery' => (int, int),
    ?'block' => bool,
    ?'block_store' => ?string,
    ?'block_lock_seconds' => int,
    ?'block_wait_seconds' => int,
);
