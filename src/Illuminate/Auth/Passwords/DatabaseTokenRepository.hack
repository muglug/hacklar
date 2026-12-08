namespace Illuminate\Auth\Passwords;

use type Hacklar\{Clock, Comparison, Executor, Sql, Writes};
use type Illuminate\Contracts\Auth\CanResetPassword;
use type Illuminate\Contracts\Hashing\Hasher;

/**
 * Laravel's DatabaseTokenRepository over the `email`, `token` and
 * `created_at` columns of the reset table. It writes raw SQL through
 * Hacklar\Sql rather than the string-column query builder, and reads the
 * time from a Hacklar\Clock, which tests freeze in place of Carbon's test
 * clock. created_at is stored as "Y-m-d H:i:s" in UTC, as Carbon writes it.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend Laravel's token repository. */
class DatabaseTokenRepository implements TokenRepositoryInterface {
    const string DATE_FORMAT = 'Y-m-d H:i:s';

    protected Clock $clock;

    public function __construct(
        protected Executor $connection,
        protected Hasher $hasher,
        protected string $table,
        protected string $hashKey,
        protected int $expires = 3600,
        protected int $throttle = 60,
        ?Clock $clock = null,
    ) {
        Sql::identifier($table);
        $this->clock = $clock ?? new Clock();
    }

    public async function create(CanResetPassword $user): Awaitable<string> {
        $email = $user->getEmailForPasswordReset();
        await $this->deleteExisting($user);
        $token = $this->createNewToken();
        await Writes::insert(
            $this->connection,
            $this->table,
            vec[$this->getPayload($email, $token)],
        );
        return $token;
    }

    // Delete all existing reset tokens from the database.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    protected async function deleteExisting(
        CanResetPassword $user,
    ): Awaitable<int> {
        $result = await $this->connection->execute(
            Sql::raw('DELETE FROM ')->then(Sql::identifier($this->table))
                ->then(Sql::raw(' WHERE '))
                ->then(Sql::compare(
                    'email',
                    Comparison::EQ,
                    $user->getEmailForPasswordReset(),
                )),
        );
        return $result['affected'];
    }

    // Build the record payload for the table.
    protected function getPayload(
        string $email,
        string $token,
    ): dict<string, \HackCompat\Scalar> {
        return dict[
            'email' => $email,
            'token' => $this->hasher->make($token),
            'created_at' => $this->format($this->clock->timestamp()),
        ];
    }

    public async function exists(
        CanResetPassword $user,
        string $token,
    ): Awaitable<bool> {
        $record = await $this->record($user);
        if ($record is null) return false;
        $hashed = $record['token'] ?? null;
        return !$this->tokenExpired((string)($record['created_at'] ?? '')) &&
            $hashed is string &&
            $this->hasher->check($token, $hashed);
    }

    private async function record(
        CanResetPassword $user,
    ): Awaitable<?\HackCompat\RawRow> {
        $result = await $this->connection->execute(
            Sql::raw('SELECT * FROM ')->then(Sql::identifier($this->table))
                ->then(Sql::raw(' WHERE '))
                ->then(Sql::compare(
                    'email',
                    Comparison::EQ,
                    $user->getEmailForPasswordReset(),
                ))
                ->then(Sql::raw(' LIMIT 1')),
        );
        return $result['rows'][0] ?? null;
    }

    // Whether the token has expired.
    protected function tokenExpired(string $createdAt): bool {
        return $this->parse($createdAt) + $this->expires <
            $this->clock->timestamp();
    }

    public async function recentlyCreatedToken(
        CanResetPassword $user,
    ): Awaitable<bool> {
        $record = await $this->record($user);
        return $record is nonnull &&
            $this->tokenRecentlyCreated((string)($record['created_at'] ?? ''));
    }

    // Whether the token was recently created.
    protected function tokenRecentlyCreated(string $createdAt): bool {
        if ($this->throttle <= 0) return false;
        return $this->parse($createdAt) + $this->throttle >
            $this->clock->timestamp();
    }

    public async function delete(CanResetPassword $user): Awaitable<void> {
        await $this->deleteExisting($user);
    }

    public async function deleteExpired(): Awaitable<void> {
        await $this->connection->execute(
            Sql::raw('DELETE FROM ')->then(Sql::identifier($this->table))
                ->then(Sql::raw(' WHERE '))
                ->then(Sql::compare(
                    'created_at',
                    Comparison::LT,
                    $this->format($this->clock->timestamp() - $this->expires),
                )),
        );
    }

    // Create a new token for the user.
    public function createNewToken(): string {
        return \hash_hmac(
            'sha256',
            \Illuminate\Support\Str::random(40),
            $this->hashKey,
        ) as string;
    }

    // The database connection instance.
    public function getConnection(): Executor {
        return $this->connection;
    }

    // The hasher instance.
    public function getHasher(): Hasher {
        return $this->hasher;
    }

    private function format(int $timestamp): string {
        return (string)\gmdate(self::DATE_FORMAT, $timestamp);
    }

    private function parse(string $createdAt): int {
        $date = \DateTimeImmutable::createFromFormat(
            '!'.self::DATE_FORMAT,
            $createdAt,
            new \DateTimeZone('UTC'),
        );
        return $date is \DateTimeImmutable ? (int)$date->getTimestamp() : 0;
    }
}
