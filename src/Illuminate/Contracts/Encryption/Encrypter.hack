namespace Illuminate\Contracts\Encryption;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Preserve Laravel's public encryption contract. */
interface Encrypter {
    public function encrypt(mixed $value, bool $serialize = true): string;
    public function decrypt(string $payload, bool $unserialize = true): mixed;
    public function getKey(): string;
    public function getAllKeys(): vec<string>;
    public function getPreviousKeys(): vec<string>;
}
