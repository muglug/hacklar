namespace Illuminate\Hashing;

abstract class AbstractHasher {
    public function info(string $hashedValue): dict<arraykey, mixed> {
        return \password_get_info($hashedValue);
    }

    public function check(
        string $value,
        ?string $hashedValue,
        dict<string, mixed> $_options = dict[],
    ): bool {
        if ($hashedValue is null || $hashedValue === '') return false;
        return \password_verify($value, $hashedValue);
    }
}
