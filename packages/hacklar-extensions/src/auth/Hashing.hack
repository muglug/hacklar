namespace Hacklar;

abstract final class Hashing {
    public static function configured(): \Hacklar\Hashing\BcryptHasher {
        $limit = \getenv('BCRYPT_LIMIT');
        return new \Hacklar\Hashing\BcryptHasher(dict[
            'rounds' => \Hacklar\Support\Env::integer('BCRYPT_ROUNDS', 12),
            'verify' => \Hacklar\Support\Env::flag('HASH_VERIFY', true),
            'limit' => $limit is string && $limit !== '' ? (int)$limit : null,
        ]);
    }
}
