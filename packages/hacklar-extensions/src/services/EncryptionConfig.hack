namespace Hacklar;

use namespace HH\Lib\{Str, Vec};
use type \Illuminate\Encryption\Encrypter;

final class EncryptionConfig {
    public function __construct(
        private ?string $key = null,
        private string $cipher = 'aes-256-cbc',
        private vec<string> $previousKeys = vec[],
    ) {}

    public function key(): ?string {
        return $this->key;
    }

    public function cipher(): string {
        return $this->cipher;
    }

    public function previousKeys(): vec<string> {
        return $this->previousKeys;
    }

    public static function configuredCipher(): \Hacklar\Cipher {
        $value = \getenv('APP_CIPHER');
        return \Hacklar\Cipher::assert(
            $value is string ? Str\lowercase($value) : 'aes-256-cbc',
        );
    }

    public static function fromEnvironment(): EncryptionConfig {
        $key = \getenv('APP_KEY');
        $previous = \getenv('APP_PREVIOUS_KEYS');
        return new self(
            $key is string ? $key : null,
            self::configuredCipher(),
            $previous is string && $previous !== ''
                ? Str\split($previous, ',')
                : vec[],
        );
    }

    public static function configured(): Encrypter {
        $config = self::fromEnvironment();
        $decode = (string $configured) ==>
            Str\starts_with($configured, 'base64:')
                ? (\base64_decode(Str\slice($configured, 7), true) as string)
                : $configured;
        return (
            new Encrypter($decode($config->key ?? ''), $config->cipher)
        )->previousKeys(Vec\map($config->previousKeys, $decode));
    }
}
