namespace Illuminate\Broadcasting\Mercure;

use type HackCompat\Broadcasting\MercureTokenFactory;

/**
 * Laravel's end-to-end encryption for Mercure's private-encrypted-
 * channels: each channel's key is derived from the shared key with HKDF,
 * and payloads are compact JWEs ("dir" key management, A256GCM content
 * encryption). Laravel builds the JWE with web-token/jwt-library; here it
 * is built with OpenSSL's AES-256-GCM, so that library is not needed, and
 * the HKDF is computed with HMAC since HHVM has no hash_hkdf.
 */
final class ChannelEncrypter {
    // Create a new channel encrypter instance for the 32-byte key.
    public function __construct(protected string $key) {
        if (\HH\Lib\Str\length($key) !== 32)
            throw new \InvalidArgumentException(
                'The Mercure channel encryption key must be exactly 32 bytes.',
            );
    }

    // Encrypt the given plaintext for the given channel as a compact JWE.
    public function encrypt(string $plaintext, string $channel): string {
        $header = MercureTokenFactory::encode(
            \json_encode(dict['alg' => 'dir', 'enc' => 'A256GCM']) as string,
        );
        $iv = \random_bytes(12);
        $tag = '';
        $ciphertext = \openssl_encrypt_with_tag(
            $plaintext,
            'aes-256-gcm',
            $this->channelKey($channel),
            \OPENSSL_RAW_DATA,
            $iv,
            inout $tag,
            $header,
            16,
        );
        if (!($ciphertext is string))
            throw new \RuntimeException('Could not encrypt the data.');
        return $header.
            '..'.
            MercureTokenFactory::encode($iv).
            '.'.
            MercureTokenFactory::encode($ciphertext).
            '.'.
            MercureTokenFactory::encode((string)$tag);
    }

    // Derive the given channel's 32-byte key: PHP's hash_hkdf('sha256',
    // key, 32, channel), which HHVM lacks, as RFC 5869 HKDF with an empty
    // salt (one expansion block covers 32 bytes).
    public function channelKey(string $channel): string {
        $prk = \hash_hmac(
            'sha256',
            $this->key,
            \HH\Lib\Str\repeat("\0", 32),
            true,
        ) as string;
        return \hash_hmac('sha256', $channel."\x01", $prk, true) as string;
    }

    // Get the given channel's key as a JSON Web Key for the client.
    public function channelJwk(
        string $channel,
    ): shape('kty' => string, 'k' => string, 'alg' => string, 'use' => string) {
        return shape(
            'kty' => 'oct',
            'k' => MercureTokenFactory::encode($this->channelKey($channel)),
            'alg' => 'A256GCM',
            'use' => 'enc',
        );
    }
}
