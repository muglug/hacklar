namespace Illuminate\Encryption;

use namespace HH\Lib\{Regex, SecureRandom, Str, Vec};
use type Illuminate\Contracts\Encryption\{DecryptException, EncryptException};

type EncryptionPayload = shape(
    'iv' => string,
    'value' => string,
    'mac' => string,
    'tag' => ?string,
);

/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel supports custom encrypters overriding its protected helpers. */
class Encrypter
    implements
        \Illuminate\Contracts\Encryption\Encrypter,
        \Illuminate\Contracts\Encryption\StringEncrypter {
    private static dict<string, shape('size' => int, 'aead' => bool)>
        $supportedCiphers = dict[
            'aes-128-cbc' => shape('size' => 16, 'aead' => false),
            'aes-256-cbc' => shape('size' => 32, 'aead' => false),
            'aes-128-gcm' => shape('size' => 16, 'aead' => true),
            'aes-256-gcm' => shape('size' => 32, 'aead' => true),
        ];

    protected string $key;
    protected string $cipher;
    protected vec<string> $previousKeys = vec[];

    public function __construct(string $key, string $cipher = 'aes-128-cbc') {
        if (!static::supported($key, $cipher))
            throw self::unsupportedCipher();
        $this->key = $key;
        $this->cipher = Str\lowercase($cipher);
    }

    private static function unsupportedCipher(): \RuntimeException {
        $ciphers = Str\join(Vec\keys(self::$supportedCiphers), ', ');
        return new \RuntimeException(
            'Unsupported cipher or incorrect key length. Supported ciphers are: '.
            $ciphers.
            '.',
        );
    }

    public static function supported(string $key, string $cipher): bool {
        $settings = self::$supportedCiphers[Str\lowercase($cipher)] ?? null;
        return $settings is nonnull && Str\length($key) === $settings['size'];
    }

    public static function generateKey(string $cipher): string {
        $settings = self::$supportedCiphers[Str\lowercase($cipher)] ?? null;
        return SecureRandom\string($settings['size'] ?? 32);
    }

    public function encrypt(mixed $value, bool $serialize = true): string {
        $plaintext = $serialize
            ? \serialize($value, dict['forcePHPArrays' => true])
            : (string)$value;
        $iv = SecureRandom\string(
            \openssl_cipher_iv_length($this->cipher) as int,
        );
        $tag = '';
        $aead = self::$supportedCiphers[$this->cipher]['aead'];
        if ($aead) {
            $encrypted = \openssl_encrypt_with_tag(
                $plaintext,
                $this->cipher,
                $this->key,
                0,
                $iv,
                inout $tag,
            );
        } else {
            $encrypted =
                \openssl_encrypt($plaintext, $this->cipher, $this->key, 0, $iv);
        }
        if (!($encrypted is string))
            throw new EncryptException('Could not encrypt the data.');

        $iv = \base64_encode($iv);
        $error = null;
        $json = \json_encode_with_error(
            shape(
                'iv' => $iv,
                'value' => $encrypted,
                'mac' => $aead ? '' : $this->hash($iv, $encrypted, $this->key),
                'tag' => \base64_encode($tag as string),
            ),
            inout $error,
            \JSON_UNESCAPED_SLASHES,
        );
        if ($error is nonnull || !($json is string))
            throw new EncryptException('Could not encrypt the data.');
        return \base64_encode($json);
    }

    public function encryptString(string $value): string {
        return $this->encrypt($value, false);
    }

    public function decrypt(string $payload, bool $unserialize = true): mixed {
        $data = $this->getJsonPayload($payload);
        $iv = \base64_decode($data['iv']) as string;
        $encodedTag = $data['tag'] ?? '';
        $tag = $encodedTag === '' || $encodedTag === '0'
            ? null
            : \base64_decode($encodedTag) as string;
        $this->ensureTagIsValid($tag);

        $validateMac = $this->shouldValidateMac();
        $validKey = null;
        $plaintext = false;
        foreach ($this->getAllKeys() as $index => $key) {
            if ($validateMac) {
                $valid = $index === 0
                    ? $this->validMac($data)
                    : $this->validMacForKey($data, $key);
                if ($valid && $validKey is null) $validKey = $key;
            } else {
                $plaintext = \openssl_decrypt(
                    $data['value'],
                    $this->cipher,
                    $key,
                    0,
                    $iv,
                    $tag ?? '',
                );
                if ($plaintext is string) break;
            }
        }
        if ($validateMac) {
            if ($validKey is null)
                throw new DecryptException('The MAC is invalid.');
            $plaintext = \openssl_decrypt(
                $data['value'],
                $this->cipher,
                $validKey,
                0,
                $iv,
            );
        }
        if (!($plaintext is string))
            throw new DecryptException('Could not decrypt the data.');
        return $unserialize ? \unserialize($plaintext) : $plaintext;
    }

    public function decryptString(string $payload): string {
        return $this->decrypt($payload, false) as string;
    }

    protected function hash(string $iv, string $value, string $key): string {
        return \hash_hmac('sha256', $iv.$value, $key) as string;
    }

    protected function getJsonPayload(string $payload): EncryptionPayload {
        $decoded = self::decode(\base64_decode($payload) as string);
        if (!$this->validPayload($decoded))
            throw new DecryptException('The payload is invalid.');

        $data = $decoded as dict<_, _>;
        return shape(
            'iv' => ($data['iv'] ?? null) as string,
            'value' => ($data['value'] ?? null) as string,
            'mac' => ($data['mac'] ?? null) as string,
            'tag' => ($data['tag'] ?? null) as ?string,
        );
    }

    protected function validPayload(mixed $payload): bool {
        if (!($payload is dict<_, _>)) return false;
        foreach (vec['iv', 'value', 'mac'] as $field)
            if (!(($payload[$field] ?? null) is string)) return false;
        $tag = $payload['tag'] ?? null;
        if (!($tag is null || $tag is string)) return false;

        // HHVM's strict decoding ignores data after the padding, which
        // PHP's rejects, so check the alphabet and padding first.
        $encoded = ($payload['iv'] ?? null) as string;
        if (!Regex\matches($encoded, re'#^[A-Za-z0-9+/]*={0,2}$#'))
            return false;
        $iv = \base64_decode($encoded, true);
        return $iv is string &&
            Str\length($iv) === \openssl_cipher_iv_length($this->cipher);
    }

    protected function validMac(EncryptionPayload $payload): bool {
        return $this->validMacForKey($payload, $this->key);
    }

    protected function validMacForKey(
        EncryptionPayload $payload,
        string $key,
    ): bool {
        return \hash_equals(
            $this->hash($payload['iv'], $payload['value'], $key),
            $payload['mac'],
        ) ===
            true;
    }

    protected function ensureTagIsValid(?string $tag): void {
        $aead = self::$supportedCiphers[$this->cipher]['aead'];
        if ($aead && ($tag is null || Str\length($tag) !== 16))
            throw new DecryptException('Could not decrypt the data.');
        if (!$aead && $tag is nonnull)
            throw new DecryptException(
                'Unable to use tag because the cipher algorithm does not support AEAD.',
            );
    }

    protected function shouldValidateMac(): bool {
        return !self::$supportedCiphers[$this->cipher]['aead'];
    }

    public static function appearsEncrypted(mixed $value): bool {
        if (!($value is string)) return false;
        $json = \base64_decode($value, true);
        if (!($json is string)) return false;
        $payload = self::decode($json);
        return $payload is dict<_, _> &&
            isset($payload['iv'], $payload['value'], $payload['mac']);
    }

    private static function decode(string $json): mixed {
        return \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS);
    }

    public function getKey(): string {
        return $this->key;
    }

    public function getAllKeys(): vec<string> {
        return Vec\concat(vec[$this->key], $this->previousKeys);
    }

    public function getPreviousKeys(): vec<string> {
        return $this->previousKeys;
    }

    public function previousKeys(vec<string> $keys): this {
        foreach ($keys as $key)
            if (!static::supported($key, $this->cipher))
                throw self::unsupportedCipher();
        $this->previousKeys = $keys;
        return $this;
    }
}
