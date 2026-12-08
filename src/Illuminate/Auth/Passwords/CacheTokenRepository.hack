namespace Illuminate\Auth\Passwords;

use type Hacklar\Clock;
use type Illuminate\Cache\Repository;
use type Illuminate\Contracts\Auth\CanResetPassword;
use type Illuminate\Contracts\Hashing\Hasher;

/**
 * Laravel's CacheTokenRepository: each user's hashed token and its
 * creation time, under the hash of their email. The time comes from a
 * Hacklar\Clock, which tests freeze in place of Carbon's test clock.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend Laravel's token repository. */
class CacheTokenRepository implements TokenRepositoryInterface {
    protected string $format = 'Y-m-d H:i:s';
    protected Clock $clock;

    public function __construct(
        protected Repository $cache,
        protected Hasher $hasher,
        protected string $hashKey,
        protected int $expires = 3600,
        protected int $throttle = 60,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?Clock $clock = null,
    ) {
        $this->clock = $clock ?? new Clock();
    }

    public async function create(CanResetPassword $user): Awaitable<string> {
        await $this->delete($user);
        $token = \hash_hmac(
            'sha256',
            \Illuminate\Support\Str::random(40),
            $this->hashKey,
        ) as string;
        await $this->cache->put(
            $this->cacheKey($user),
            vec[
                $this->hasher->make($token),
                \gmdate($this->format, $this->clock->timestamp()),
            ],
            $this->expires,
        );
        return $token;
    }

    public async function exists(
        CanResetPassword $user,
        string $token,
    ): Awaitable<bool> {
        list($record, $createdAt) = await $this->record($user);
        return $record is nonnull &&
            !$this->tokenExpired($createdAt) &&
            $this->hasher->check($token, $record);
    }

    private async function record(
        CanResetPassword $user,
    ): Awaitable<(?string, string)> {
        $value = await $this->cache->get($this->cacheKey($user));
        if (!($value is vec<_>)) return tuple(null, '');
        $record = $value[0] ?? null;
        $createdAt = $value[1] ?? null;
        return tuple(
            $record is string && $record !== '' ? $record : null,
            $createdAt is string ? $createdAt : '',
        );
    }

    // Whether the token has expired.
    protected function tokenExpired(string $createdAt): bool {
        return $this->parse($createdAt) + $this->expires <
            $this->clock->timestamp();
    }

    public async function recentlyCreatedToken(
        CanResetPassword $user,
    ): Awaitable<bool> {
        list($record, $createdAt) = await $this->record($user);
        return $record is nonnull && $this->tokenRecentlyCreated($createdAt);
    }

    // Whether the token was recently created.
    protected function tokenRecentlyCreated(string $createdAt): bool {
        if ($this->throttle <= 0) return false;
        return $this->parse($createdAt) + $this->throttle >
            $this->clock->timestamp();
    }

    public async function delete(CanResetPassword $user): Awaitable<void> {
        await $this->cache->forget($this->cacheKey($user));
    }

    // The cache expires records itself.
    public async function deleteExpired(): Awaitable<void> {}

    // The cache key for the user's token.
    public function cacheKey(CanResetPassword $user): string {
        return \hash('sha256', $user->getEmailForPasswordReset()) as string;
    }

    private function parse(string $createdAt): int {
        $date = \DateTimeImmutable::createFromFormat(
            '!'.$this->format,
            $createdAt,
            new \DateTimeZone('UTC'),
        );
        return $date is \DateTimeImmutable ? (int)$date->getTimestamp() : 0;
    }
}
