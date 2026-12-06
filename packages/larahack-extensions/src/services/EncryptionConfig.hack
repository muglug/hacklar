namespace Lara;

use namespace HH\Lib\{Str, Vec};
use type \Illuminate\Encryption\Encrypter;

abstract final class EncryptionConfig {
    public static function configuredCipher(): \Lara\Cipher {
        $value = \getenv('APP_CIPHER');
        return \Lara\Cipher::assert(
            $value is string ? Str\lowercase($value) : 'aes-256-cbc',
        );
    }

    public static function configured(): Encrypter {
        $key = \getenv('APP_KEY');
        $previous = \getenv('APP_PREVIOUS_KEYS');
        $decode = (string $configured) ==>
            Str\starts_with($configured, 'base64:')
                ? (\base64_decode(Str\slice($configured, 7), true) as string)
                : $configured;
        return (
            new Encrypter(
                $decode($key is string ? $key : ''),
                self::configuredCipher(),
            )
        )->previousKeys(Vec\map(
            $previous is string && $previous !== ''
                ? Str\split($previous, ',')
                : vec[],
            $decode,
        ));
    }
}
