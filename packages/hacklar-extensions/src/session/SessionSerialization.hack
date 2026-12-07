namespace Hacklar;

enum SessionSerialization: string {
    PHP = 'php';
    JSON = 'json';
}

type SessionConfig = shape(
    ?'cookie' => string,
    ?'serialization' => SessionSerialization,
    ?'encrypt' => bool,
);
