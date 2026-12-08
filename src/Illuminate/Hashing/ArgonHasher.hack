namespace Illuminate\Hashing;

/**
 * Laravel's Illuminate\Hashing\ArgonHasher. HHVM's password_hash has no
 * Argon2 support (PASSWORD_ARGON2I is not defined), so make() throws
 * Laravel's "Argon2 hashing not supported." there; check(), info() and
 * verifyConfiguration() still read Argon2 hashes.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Preserve Laravel's extensible hashing driver. */
class ArgonHasher
    extends AbstractHasher
    implements \Illuminate\Contracts\Hashing\Hasher {
    // The default memory cost factor.
    protected int $memory = 1024;

    // The default time cost factor.
    protected int $time = 2;

    // The default threads factor.
    protected int $threads = 2;

    // Indicates whether to perform an algorithm check.
    protected bool $verifyAlgorithm = false;

    // Create a new hasher instance.
    public function __construct(dict<string, mixed> $options = dict[]) {
        $this->time = (int)($options['time'] ?? $this->time);
        $this->memory = (int)($options['memory'] ?? $this->memory);
        $this->threads = $this->threads($options);
        $this->verifyAlgorithm = ($options['verify'] ?? $this->verifyAlgorithm)
            as bool;
    }

    // Hash the given value.
    public function make(
        string $value,
        dict<string, mixed> $options = dict[],
    ): string {
        $algorithm = $this->algorithm();
        if ($algorithm is null)
            throw new \RuntimeException('Argon2 hashing not supported.');
        try {
            $hash = \password_hash($value, $algorithm, dict[
                'memory_cost' => $this->memory($options),
                'time_cost' => $this->time($options),
                'threads' => $this->threads($options),
            ]);
        } catch (\Error $_) {
            throw new \RuntimeException('Argon2 hashing not supported.');
        }
        if (!($hash is string))
            throw new \RuntimeException('Argon2 hashing not supported.');
        return $hash;
    }

    // The algorithm that should be used for hashing, or null when the
    // runtime has no Argon2 support.
    protected function algorithm(): ?int {
        return \defined('PASSWORD_ARGON2I')
            ? (int)\constant('PASSWORD_ARGON2I')
            : null;
    }

    // Check the given plain value against a hash.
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
                'This password does not use the Argon2i algorithm.',
            );
        return parent::check($value, $hashedValue, $options);
    }

    // Check if the given hash has been hashed using the given options.
    public function needsRehash(
        string $hashedValue,
        dict<string, mixed> $options = dict[],
    ): bool {
        $algorithm = $this->algorithm();
        if ($algorithm is null) return true;
        return \password_needs_rehash($hashedValue, $algorithm, dict[
            'memory_cost' => $this->memory($options),
            'time_cost' => $this->time($options),
            'threads' => $this->threads($options),
        ]);
    }

    // Verifies that the configuration is less than or equal to what is
    // configured.
    public function verifyConfiguration(string $value): bool {
        return $this->isUsingCorrectAlgorithm($value) &&
            $this->isUsingValidOptions($value);
    }

    // Verify the hashed value's algorithm.
    protected function isUsingCorrectAlgorithm(string $hashedValue): bool {
        return ($this->info($hashedValue)['algoName'] ?? null) === 'argon2i';
    }

    // Verify the hashed value's options.
    protected function isUsingValidOptions(string $hashedValue): bool {
        $options = $this->info($hashedValue)['options'] ?? null;
        if (!($options is KeyedContainer<_, _>)) return false;
        $memory = $options['memory_cost'] ?? null;
        $time = $options['time_cost'] ?? null;
        $threads = $options['threads'] ?? null;
        if (!($memory is int) || !($time is int) || !($threads is int))
            return false;
        return $memory <= $this->memory &&
            $time <= $this->time &&
            $threads <= $this->threads;
    }

    // Set the default password memory factor.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent setter. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setMemory(int $memory): this {
        $this->memory = $memory;
        return $this;
    }

    // Set the default password timing factor.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent setter. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setTime(int $time): this {
        $this->time = $time;
        return $this;
    }

    // Set the default password threads factor.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent setter. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setThreads(int $threads): this {
        $this->threads = $threads;
        return $this;
    }

    // Extract the memory cost value from the options array.
    protected function memory(dict<string, mixed> $options): int {
        return (int)($options['memory'] ?? $this->memory);
    }

    // Extract the time cost value from the options array.
    protected function time(dict<string, mixed> $options): int {
        return (int)($options['time'] ?? $this->time);
    }

    // Extract the thread's value from the options array.
    protected function threads(dict<string, mixed> $options): int {
        if (
            \defined('PASSWORD_ARGON2_PROVIDER') &&
            \constant('PASSWORD_ARGON2_PROVIDER') === 'sodium'
        )
            return 1;
        return (int)($options['threads'] ?? $this->threads);
    }
}
