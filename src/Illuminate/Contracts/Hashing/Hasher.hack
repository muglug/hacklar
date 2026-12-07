namespace Illuminate\Contracts\Hashing;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Framework contract also supports application hashing drivers. */
interface Hasher {
    public function info(string $hashedValue): dict<arraykey, mixed>;
    public function make(
        string $value,
        dict<string, mixed> $options = dict[],
    ): string;
    public function check(
        string $value,
        ?string $hashedValue,
        dict<string, mixed> $options = dict[],
    ): bool;
    public function needsRehash(
        string $hashedValue,
        dict<string, mixed> $options = dict[],
    ): bool;
}
