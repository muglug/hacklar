namespace Hacklar;

abstract final class Hashing {
    public static function configured(): \Illuminate\Hashing\BcryptHasher {
        $limit = \getenv('BCRYPT_LIMIT');
        return new \Illuminate\Hashing\BcryptHasher(dict[
            'rounds' => \Illuminate\Support\Env::integer('BCRYPT_ROUNDS', 12),
            'verify' => \Illuminate\Support\Env::flag('HASH_VERIFY', true),
            'limit' => $limit is string && $limit !== '' ? (int)$limit : null,
        ]);
    }
}
