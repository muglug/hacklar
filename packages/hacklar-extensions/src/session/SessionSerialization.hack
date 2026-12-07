namespace Hacklar;

enum SessionSerialization: string {
    PHP = 'php';
    JSON = 'json';
}

type SessionConfig = shape(
    ?'cookie' => string,
    ?'serialization' => SessionSerialization,
    ?'encrypt' => bool,
    ?'block' => bool,
    ?'block_store' => ?string,
    ?'block_lock_seconds' => int,
    ?'block_wait_seconds' => int,
);
