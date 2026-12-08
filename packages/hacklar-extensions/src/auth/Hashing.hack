namespace Hacklar;

// The application's hash manager, from the environment as Laravel's
// config/hashing.php reads it.
abstract final class Hashing {
    public static function configured(): \Illuminate\Hashing\HashManager {
        $limit = \getenv('BCRYPT_LIMIT');
        $container = new \Illuminate\Container\Container();
        $container->instance<\Illuminate\Config\Repository>(
            new \Illuminate\Config\Repository(dict[
                'hashing' => dict[
                    'driver' =>
                        \Illuminate\Support\Env::get('HASH_DRIVER', 'bcrypt'),
                    'bcrypt' => dict[
                        'rounds' => \Illuminate\Support\Env::integer(
                            'BCRYPT_ROUNDS',
                            12,
                        ),
                        'verify' =>
                            \Illuminate\Support\Env::flag('HASH_VERIFY', true),
                        'limit' => $limit is string && $limit !== ''
                            ? (int)$limit
                            : null,
                    ],
                    'argon' => dict[
                        'memory' => \Illuminate\Support\Env::integer(
                            'ARGON_MEMORY',
                            65536,
                        ),
                        'threads' => \Illuminate\Support\Env::integer(
                            'ARGON_THREADS',
                            1,
                        ),
                        'time' =>
                            \Illuminate\Support\Env::integer('ARGON_TIME', 4),
                        'verify' =>
                            \Illuminate\Support\Env::flag('HASH_VERIFY', true),
                    ],
                ],
            ]),
        );
        return new \Illuminate\Hashing\HashManager($container);
    }
}
