namespace Lara;

use namespace HH\Lib\{IO, SecureRandom, Str, Vec};

enum Cipher: string as string {
  AES128CBC = 'aes-128-cbc';
  AES256CBC = 'aes-256-cbc';
  AES128GCM = 'aes-128-gcm';
  AES256GCM = 'aes-256-gcm';
}

final class Encrypter {
  private vec<string> $keys = vec[];
  public function __construct(
    private Cipher $cipher,
    string $current,
    vec<string> $previous = vec[],
  ) {
    foreach (Vec\concat(vec[$current], $previous) as $configured) {
      $key = Str\starts_with($configured, 'base64:')
        ? \base64_decode(Str\slice($configured, 7), true)
        : $configured;
      if (Str\length((string)$key) !== self::keySize($cipher))
        throw new \InvalidArgumentException(
          'Incorrect encryption key length or encoding',
        );
      $this->keys[] = (string)$key;
    }
  }

  public static function configuredCipher(): Cipher {
    $value = \getenv('APP_CIPHER');
    return
      Cipher::assert($value is string ? Str\lowercase($value) : 'aes-256-cbc');
  }

  public static function configured(): Encrypter {
    $key = \getenv('APP_KEY');
    $previous = \getenv('APP_PREVIOUS_KEYS');
    return new Encrypter(
      self::configuredCipher(),
      $key is string ? $key : '',
      $previous is string && $previous !== ''
        ? Str\split($previous, ',')
        : vec[],
    );
  }

  private static function keySize(Cipher $cipher): int {
    return
      $cipher === Cipher::AES128CBC || $cipher === Cipher::AES128GCM ? 16 : 32;
  }

  public static function generate(Cipher $cipher): string {
    return
      'base64:'.\base64_encode(SecureRandom\string(self::keySize($cipher)));
  }

  private function gcm(): bool {
    return $this->cipher === Cipher::AES128GCM ||
      $this->cipher === Cipher::AES256GCM;
  }

  public function encrypt(string $plaintext): string {
    $key = $this->keys[0];
    $gcm = $this->gcm();
    $iv = SecureRandom\string($gcm ? 12 : 16);
    $tag = '';
    if ($gcm) {
      $bytes = \openssl_encrypt_with_tag(
        $plaintext,
        $this->cipher,
        $key,
        \OPENSSL_RAW_DATA,
        $iv,
        inout $tag,
      );
    } else {
      $bytes = \openssl_encrypt(
        $plaintext,
        $this->cipher,
        $key,
        \OPENSSL_RAW_DATA,
        $iv,
      );
    }
    invariant($bytes is string, 'Encryption failed');
    $iv64 = \base64_encode($iv);
    $value = \base64_encode($bytes);
    $mac = $gcm ? '' : \hash_hmac('sha256', $iv64.$value, $key);
    return \base64_encode(
      \json_encode(shape(
        'iv' => $iv64,
        'value' => $value,
        'mac' => $mac,
        'tag' => \base64_encode($tag as string),
      )) as string,
    );
  }

  private static function decode(string $payload): mixed {
    $json = \base64_decode($payload, true);
    return $json is string
      ? \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS)
      : null;
  }

  private static function cookiePrefix(string $name, string $key): string {
    return (\hash_hmac('sha1', $name.'v2', $key) as string).'|';
  }
  public function sealCookie(string $name, string $value): string {
    return $this->encrypt(self::cookiePrefix($name, $this->keys[0]).$value);
  }
  public function openCookie(string $name, string $ciphertext): string {
    $plain = $this->decrypt($ciphertext);
    foreach ($this->keys as $key) {
      $prefix = self::cookiePrefix($name, $key);
      if (Str\starts_with($plain, $prefix))
        return Str\slice($plain, Str\length($prefix));
    }
    throw new \UnexpectedValueException('Invalid encrypted cookie');
  }

  public function decrypt(string $payload): string {
    return $this->decryptWithKey($payload)['value'];
  }

  public function decryptWithKey(
    string $payload,
  ): shape('value' => string, 'previous' => bool) {
    $error = new \UnexpectedValueException('Invalid encrypted value');
    $data = self::decode($payload);
    if (!($data is dict<_, _>)) throw $error;
    $encodedIv = $data['iv'] ?? null;
    $value = $data['value'] ?? null;
    $mac = $data['mac'] ?? null;
    $encodedTag = $data['tag'] ?? '';
    if (
      !($encodedIv is string) ||
      !($value is string) ||
      !($mac is string) ||
      !($encodedTag is string)
    ) throw $error;
    $iv = \base64_decode($encodedIv, true);
    $bytes = \base64_decode($value, true);
    $tag = \base64_decode($encodedTag, true);
    $gcm = $this->gcm();
    if (
      !($iv is string) ||
      Str\length($iv) !== ($gcm ? 12 : 16) ||
      !($bytes is string) ||
      !($tag is string) ||
      Str\length($tag) !== ($gcm ? 16 : 0) ||
      ($gcm && $mac !== '')
    ) throw $error;
    foreach ($this->keys as $index => $key) {
      if (
        !$gcm &&
        !\hash_equals(
          \hash_hmac('sha256', $encodedIv.$value, $key) as string,
          $mac,
        )
      ) continue;
      $plain = \openssl_decrypt(
        $bytes,
        $this->cipher,
        $key,
        \OPENSSL_RAW_DATA,
        $iv,
        $tag,
      );
      if ($plain is string)
        return shape('value' => $plain, 'previous' => $index !== 0);
    }
    throw $error;
  }
}

final class EncryptedDisk implements StorageDisk {
  public function __construct(
    private StorageDisk $disk,
    private Encrypter $crypt,
  ) {}
  public async function read(string $key): Awaitable<?string> {
    $value = await $this->disk->read($key);
    return $value is null ? null : $this->crypt->decrypt($value);
  }
  public async function stat(string $key): Awaitable<?FileMetadata> {
    $meta = await $this->disk->stat($key);
    if ($meta is null) return null;
    $plain = await $this->read($key);
    if ($plain is null) return null;
    $meta['size'] = Str\length($plain);
    $info = \finfo_open(\FILEINFO_MIME_TYPE) as resource;
    try {
      $meta['type'] = \finfo_buffer($info, $plain);
    } finally {
      \finfo_close($info);
    }
    return $meta;
  }
  public function files(
    string $directory,
    bool $recursive,
  ): Awaitable<vec<string>> {
    return $this->disk->files($directory, $recursive);
  }
  public function directories(
    string $directory,
    bool $recursive,
  ): Awaitable<vec<string>> {
    return $this->disk->directories($directory, $recursive);
  }
  public function makeDirectory(string $key): Awaitable<void> {
    return $this->disk->makeDirectory($key);
  }
  public function directoryExists(string $key): Awaitable<bool> {
    return $this->disk->directoryExists($key);
  }
  public function deleteDirectory(string $key): Awaitable<void> {
    return $this->disk->deleteDirectory($key);
  }
  public async function readStream(
    string $key,
  ): Awaitable<?IO\CloseableReadHandle> {
    // The existing envelope authenticates the complete object before any bytes are exposed.
    $plaintext = await $this->read($key);
    return $plaintext is null ? null : new IO\MemoryHandle($plaintext);
  }
  public async function writeStream(
    string $key,
    IO\ReadHandle $source,
    ?int $limit = null,
  ): Awaitable<void> {
    $buffer = new IO\MemoryHandle();
    await FileTransfer::pipe($source, $buffer, $limit);
    await $this->write($key, $buffer->getBuffer());
  }
  public function write(string $key, string $contents): Awaitable<void> {
    return $this->disk->write($key, $this->crypt->encrypt($contents));
  }
  public function delete(string $key): Awaitable<void> {
    return $this->disk->delete($key);
  }
}
