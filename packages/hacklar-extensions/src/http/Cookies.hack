namespace Hacklar;

use namespace HH\Lib\{C, Regex, Str};
enum SameSite: string as string {
    STRICT = 'Strict';
    LAX = 'Lax';
    NONE = 'None';
}
type CookieOptions = shape(
    ?'path' => string,
    ?'domain' => string,
    ?'secure' => bool,
    ?'http_only' => bool,
    ?'same_site' => ?\Hacklar\SameSite,
    ?'partitioned' => bool,
    ?'max_age' => int,
    ?'expires' => int,
);
