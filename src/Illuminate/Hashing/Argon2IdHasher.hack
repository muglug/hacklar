namespace Illuminate\Hashing;

// Laravel's Illuminate\Hashing\Argon2IdHasher. As with ArgonHasher, make()
// throws on HHVM, which has no Argon2 support.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Preserve Laravel's extensible hashing driver. */
class Argon2IdHasher extends ArgonHasher {
    // Check the given plain value against a hash.
    <<__Override>>
    public function check(
        string $value,
        ?string $hashedValue,
        dict<string, mixed> $_options = dict[],
    ): bool {
        if ($hashedValue is null || $hashedValue === '') return false;
        if (
            $this->verifyAlgorithm &&
            !$this->isUsingCorrectAlgorithm($hashedValue)
        )
            throw new \RuntimeException(
                'This password does not use the Argon2id algorithm.',
            );
        return \password_verify($value, $hashedValue);
    }

    // Verify the hashed value's algorithm.
    <<__Override>>
    protected function isUsingCorrectAlgorithm(string $hashedValue): bool {
        return ($this->info($hashedValue)['algoName'] ?? null) === 'argon2id';
    }

    // The algorithm that should be used for hashing.
    <<__Override>>
    protected function algorithm(): ?int {
        return \defined('PASSWORD_ARGON2ID')
            ? (int)\constant('PASSWORD_ARGON2ID')
            : null;
    }
}
