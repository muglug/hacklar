namespace Lara\Test;

use namespace HH\Lib\Str;
use namespace Lara;

<<__EntryPoint>>
function encryption_tests(): void {
  // Laravel Classic interop fixtures from go.laravel.com v0.2.0, crypt/fixtures_test.go.
  $fixtures = dict[
    Lara\Cipher::AES256CBC =>
      'eyJpdiI6Inl5QmRvUE4wQnN0VW9vOUR1TUloRGc9PSIsInZhbHVlIjoiQzZxQktOa1hrVE5TWEl4YUVCdWlPM2d1cW0xbCszeWpTbHJEMjFNVldXK1lxZXhCSXJMaFNIOTYvdVI3bWY5cERlclBna0p0NXpMS2Z5UjN4d25wTGc9PSIsIm1hYyI6ImU2NGI2ODEzMGU5YWU1MjFhZGEwNDdlZmEyOGQwYmEwOWYyMzgyNzllYmY4NjMyYjNiN2Q1ODFiNGNhYmRjYTgiLCJ0YWciOiIifQ==',
    Lara\Cipher::AES128CBC =>
      'eyJpdiI6InErUHA2aGU2NmpuUHJRdUJWUkFWVEE9PSIsInZhbHVlIjoiREwxWmhFdlcyTHpjWWl0V2wrN3RHNXpLcDh5VU9SQXJXeE9qejk0QjZPZDRJV1BnYU95bzZLcFd3Nm9nNTZ0WjBsS0FGTTBma05Jdi9UcHhQRUNmc2c9PSIsIm1hYyI6IjVhNGJiMWZiNzZjMDUzZDA5YTJiZjJhYzkxZjQ5NGQ2NzE4ZjU1M2FjOGMwYTMzNmJlNDI3NDQzMTE4YTdmMDAiLCJ0YWciOiIifQ==',
    Lara\Cipher::AES256GCM =>
      'eyJpdiI6Ii9RY3hCVEtpM0htVFZWVGoiLCJ2YWx1ZSI6ImJUZ0t0a1NtR2ZwbmxJS0RhTExGRUp3SHBtSW5wZXY2Z2tmdmE5OFZCalhUNTNMUURTTFhheVBFL2pnLzE2a1YiLCJtYWMiOiIiLCJ0YWciOiJ2MThIdWVVSXBsaE1oZldyaWFhUFdnPT0ifQ==',
    Lara\Cipher::AES128GCM =>
      'eyJpdiI6ImpiaVJmaVVvMWhoNzQyN3EiLCJ2YWx1ZSI6IkxGTlhGSDdvc2RLQWFjenRSTktCSm9ZRXhGRENTaTNJZXI1K3J5ay9wNVdjVFRubmlUMEVYTHhOTlJ1ckJWY00iLCJtYWMiOiIiLCJ0YWciOiJrS3luYk11UmVRY3V6NGw1VHZXakhBPT0ifQ==',
  ];
  foreach ($fixtures as $cipher => $payload) {
    $length = Str\contains($cipher, '128') ? 16 : 32;
    $old = Str\repeat("\x07", $length);
    $key = \Illuminate\Encryption\Encrypter::generate($cipher);
    $enc = new \Illuminate\Encryption\Encrypter($cipher, $key, vec[$old]);
    invariant(
      $enc->decrypt($payload) ===
        'Hello from Laravel, with ünïcödé & </script>',
      'Laravel fixture with previous key',
    );
    foreach (vec['', "\x00secret\xff"] as $original) {
      $sealed = $enc->encrypt($original);
      invariant($enc->decrypt($sealed) === $original, 'Binary round trip');
      invariant($enc->encrypt($original) !== $sealed, 'Fresh IV');
    }
    $wrong = new \Illuminate\Encryption\Encrypter($cipher, $key);
    try {
      $wrong->decrypt($payload);
      throw new \LogicException('Accepted ciphertext under wrong key');
    } catch (\UnexpectedValueException $_) {
    }
  }
  echo "Encryption interoperability passed\n";
}
