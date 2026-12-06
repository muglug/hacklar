namespace Illuminate\Hashing;

use namespace HH\Lib\Str;
final class BcryptHasher {
  public function __construct(private int $rounds) {
    invariant($rounds >= 4 && $rounds <= 31, 'Invalid bcrypt cost');
  }
  public static function configured(): \Illuminate\Hashing\BcryptHasher {
    return new \Illuminate\Hashing\BcryptHasher(
      \Illuminate\Support\Env::integer('BCRYPT_ROUNDS', 12),
    );
  }
  private static function accepts(string $password): bool {
    return Str\length($password) <= 72 && !Str\contains($password, "\0");
  }
  public function make(string $password): string {
    if (!self::accepts($password))
      throw new \Lara\HttpError(
        422,
        'Password cannot exceed 72 bytes or include a null byte',
      );
    return \password_hash(
      $password,
      \PASSWORD_BCRYPT,
      dict['cost' => $this->rounds],
    ) as string;
  }
  public function check(string $password, ?string $hash): bool {
    if (!self::accepts($password)) return false;
    if ($hash is null && $this->rounds !== 12) {
      // Spend the configured bcrypt cost even when the account is unknown.
      $this->make($password);
      return false;
    }
    $digest =
      $hash ?? '$2y$12$EixZaYVK1fsbw1ZfbX3OXePaWxn96p36UMMO0dsns9lgOkvdIBqJe';
    return \password_verify($password, $digest) && $hash is nonnull;
  }
  public function needsRehash(string $hash): bool {
    return \password_needs_rehash(
      $hash,
      \PASSWORD_BCRYPT,
      dict['cost' => $this->rounds],
    );
  }
}
