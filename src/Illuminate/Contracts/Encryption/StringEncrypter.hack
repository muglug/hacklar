namespace Illuminate\Contracts\Encryption;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Preserve Laravel's public string encryption contract. */
interface StringEncrypter {
    public function encryptString(string $value): string;
    public function decryptString(string $payload): string;
}
