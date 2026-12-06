namespace Hacklar\Test;

use namespace HH\Lib\Str;
use namespace Hacklar;
use type Illuminate\Contracts\Encryption\DecryptException;

<<__EntryPoint>>
function encryption_tests(): void {
    // Laravel Classic interop fixtures from go.laravel.com v0.2.0, crypt/fixtures_test.go.
    $fixtures = dict[
        Hacklar\Cipher::AES256CBC =>
            'eyJpdiI6Inl5QmRvUE4wQnN0VW9vOUR1TUloRGc9PSIsInZhbHVlIjoiQzZxQktOa1hrVE5TWEl4YUVCdWlPM2d1cW0xbCszeWpTbHJEMjFNVldXK1lxZXhCSXJMaFNIOTYvdVI3bWY5cERlclBna0p0NXpMS2Z5UjN4d25wTGc9PSIsIm1hYyI6ImU2NGI2ODEzMGU5YWU1MjFhZGEwNDdlZmEyOGQwYmEwOWYyMzgyNzllYmY4NjMyYjNiN2Q1ODFiNGNhYmRjYTgiLCJ0YWciOiIifQ==',
        Hacklar\Cipher::AES128CBC =>
            'eyJpdiI6InErUHA2aGU2NmpuUHJRdUJWUkFWVEE9PSIsInZhbHVlIjoiREwxWmhFdlcyTHpjWWl0V2wrN3RHNXpLcDh5VU9SQXJXeE9qejk0QjZPZDRJV1BnYU95bzZLcFd3Nm9nNTZ0WjBsS0FGTTBma05Jdi9UcHhQRUNmc2c9PSIsIm1hYyI6IjVhNGJiMWZiNzZjMDUzZDA5YTJiZjJhYzkxZjQ5NGQ2NzE4ZjU1M2FjOGMwYTMzNmJlNDI3NDQzMTE4YTdmMDAiLCJ0YWciOiIifQ==',
        Hacklar\Cipher::AES256GCM =>
            'eyJpdiI6Ii9RY3hCVEtpM0htVFZWVGoiLCJ2YWx1ZSI6ImJUZ0t0a1NtR2ZwbmxJS0RhTExGRUp3SHBtSW5wZXY2Z2tmdmE5OFZCalhUNTNMUURTTFhheVBFL2pnLzE2a1YiLCJtYWMiOiIiLCJ0YWciOiJ2MThIdWVVSXBsaE1oZldyaWFhUFdnPT0ifQ==',
        Hacklar\Cipher::AES128GCM =>
            'eyJpdiI6ImpiaVJmaVVvMWhoNzQyN3EiLCJ2YWx1ZSI6IkxGTlhGSDdvc2RLQWFjenRSTktCSm9ZRXhGRENTaTNJZXI1K3J5ay9wNVdjVFRubmlUMEVYTHhOTlJ1ckJWY00iLCJtYWMiOiIiLCJ0YWciOiJrS3luYk11UmVRY3V6NGw1VHZXakhBPT0ifQ==',
    ];
    foreach ($fixtures as $cipher => $payload) {
        $length = Str\contains($cipher, '128') ? 16 : 32;
        $old = Str\repeat("\x07", $length);
        $key = \Illuminate\Encryption\Encrypter::generateKey($cipher);
        $enc = (
            new \Illuminate\Encryption\Encrypter($key, $cipher)
        )->previousKeys(vec[$old]);
        invariant(
            $enc->decryptString($payload) ===
                'Hello from Laravel, with ünïcödé & </script>',
            'Laravel fixture with previous key',
        );
        foreach (vec['', "\x00secret\xff"] as $original) {
            $sealed = $enc->encryptString($original);
            invariant(
                $enc->decryptString($sealed) === $original,
                'Binary round trip',
            );
            invariant($enc->encryptString($original) !== $sealed, 'Fresh IV');
        }
        $contract = $enc;
        foreach (
            dict[
                'N;' => null,
                'b:0;' => false,
                'i:42;' => 42,
                's:5:"hello";' => 'hello',
                'a:1:{s:4:"name";s:3:"Ada";}' => dict['name' => 'Ada'],
            ] as $serialized => $value
        ) {
            $encrypted = $contract->encrypt($value);
            invariant(
                $enc->decryptString($encrypted) === $serialized &&
                    $contract->decrypt($encrypted) === $value &&
                    \Illuminate\Encryption\Encrypter::appearsEncrypted(
                        $encrypted,
                    ),
                'Default encryption uses PHP serialization and restores typed values',
            );
        }
        invariant(
            $enc->decrypt($enc->encrypt('raw', false), false) === 'raw' &&
                $enc->getKey() === $key &&
                $enc->getAllKeys() === vec[$key, $old] &&
                $enc->getPreviousKeys() === vec[$old] &&
                !\Illuminate\Encryption\Encrypter::appearsEncrypted('plain'),
            'Raw mode and encryption key contracts match Laravel',
        );
        $wrong = new \Illuminate\Encryption\Encrypter($key, $cipher);
        try {
            $wrong->decryptString($payload);
            throw new \LogicException('Accepted ciphertext under wrong key');
        } catch (DecryptException $error) {
            $expected = Str\ends_with($cipher, '-cbc')
                ? 'The MAC is invalid.'
                : 'Could not decrypt the data.';
            invariant(
                $error->getMessage() === $expected,
                'The decrypter distinguishes MAC failure from AEAD decryption failure',
            );
        }
        try {
            $enc->decryptString(\base64_encode('{}'));
            throw new \LogicException('Accepted incomplete encryption payload');
        } catch (DecryptException $error) {
            invariant(
                $error->getMessage() === 'The payload is invalid.',
                'Malformed envelopes fail before decryption',
            );
        }
        $decoded = \json_decode(
            \base64_decode($payload, true) as string,
            true,
            512,
            \JSON_FB_HACK_ARRAYS,
        ) as dict<_, _>;
        $parts = dict($decoded);
        $cbc = Str\ends_with($cipher, '-cbc');
        $parts['tag'] = $cbc ? \base64_encode('invalid tag') : '';
        try {
            $enc->decryptString(\base64_encode(\json_encode($parts) as string));
            throw new \LogicException('Accepted an invalid authentication tag');
        } catch (DecryptException $error) {
            $expected = $cbc
                ? 'Unable to use tag because the cipher algorithm does not support AEAD.'
                : 'Could not decrypt the data.';
            invariant(
                $error->getMessage() === $expected,
                'Tag validation follows the selected cipher',
            );
        }
    }
    echo "Encryption interoperability passed\n";
}
