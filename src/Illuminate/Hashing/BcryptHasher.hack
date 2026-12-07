namespace Illuminate\Hashing;

use namespace HH\Lib\Str;

/* HAKANA_IGNORE[MissingFinalOrAbstract] Preserve Laravel's extensible hashing driver. */
class BcryptHasher
    extends AbstractHasher
    implements \Illuminate\Contracts\Hashing\Hasher {
    protected int $rounds = 12;
    protected bool $verifyAlgorithm = false;
    protected ?int $limit = null;

    public function __construct(dict<string, mixed> $options = dict[]) {
        $this->rounds = (int)($options['rounds'] ?? $this->rounds);
        $this->verifyAlgorithm = ($options['verify'] ?? $this->verifyAlgorithm)
            as bool;
        $limit = $options['limit'] ?? null;
        $this->limit = $limit is null ? null : (int)$limit;
    }

    public function make(
        string $value,
        dict<string, mixed> $options = dict[],
    ): string {
        try {
            $limit = $this->limit;
            if (
                $limit is nonnull && $limit !== 0 && Str\length($value) > $limit
            )
                throw new \InvalidArgumentException(
                    'Value is too long to hash. Value must be less than '.
                    (string)$this->limit.
                    ' bytes.',
                );
            // PHP 8 throws a ValueError for these costs, which Laravel
            // reports as unsupported; HHVM only warns.
            $cost = $this->cost($options);
            if ($cost < 4 || $cost > 31)
                throw new \RuntimeException('Bcrypt hashing not supported.');
            $hash =
                \password_hash($value, \PASSWORD_BCRYPT, dict['cost' => $cost]);
        } catch (\Error $_) {
            throw new \RuntimeException('Bcrypt hashing not supported.');
        }
        if (!($hash is string))
            throw new \RuntimeException('Bcrypt hashing not supported.');
        return $hash;
    }

    <<__Override>>
    public function check(
        string $value,
        ?string $hashedValue,
        dict<string, mixed> $options = dict[],
    ): bool {
        if ($hashedValue is null || $hashedValue === '') return false;
        if (
            $this->verifyAlgorithm &&
            !$this->isUsingCorrectAlgorithm($hashedValue)
        )
            throw new \RuntimeException(
                'This password does not use the Bcrypt algorithm.',
            );
        return parent::check($value, $hashedValue, $options);
    }

    public function needsRehash(
        string $hashedValue,
        dict<string, mixed> $options = dict[],
    ): bool {
        return \password_needs_rehash(
            $hashedValue,
            \PASSWORD_BCRYPT,
            dict['cost' => $this->cost($options)],
        );
    }

    public function verifyConfiguration(string $value): bool {
        return $this->isUsingCorrectAlgorithm($value) &&
            $this->isUsingValidOptions($value);
    }

    protected function isUsingCorrectAlgorithm(string $hashedValue): bool {
        return ($this->info($hashedValue)['algoName'] ?? null) === 'bcrypt';
    }

    protected function isUsingValidOptions(string $hashedValue): bool {
        $options = $this->info($hashedValue)['options'] ?? null;
        if (!($options is dict<_, _>)) return false;
        $cost = $options['cost'] ?? null;
        return $cost is int && $cost <= $this->rounds;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent setter is part of the public API. */
    public function setRounds(int $rounds): this {
        $this->rounds = $rounds;
        return $this;
    }

    protected function cost(dict<string, mixed> $options = dict[]): int {
        return (int)($options['rounds'] ?? $this->rounds);
    }
}
