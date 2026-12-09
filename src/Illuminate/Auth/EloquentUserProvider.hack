namespace Illuminate\Auth;

use namespace HH\Lib\{C, Str};
use type HH\MemberOf;
use type Hacklar\{
    Column,
    Comparison,
    Executor,
    HttpError,
    NamedColumn,
    Sql,
    TransactionAwareExecutor,
};
use type Illuminate\Contracts\Auth\UserProvider;
use type Illuminate\Contracts\Hashing\Hasher;
use type Illuminate\Database\Eloquent\{Builder, Model};

type EloquentUserProviderConfig<TFields, TUser, TUserRelations> = shape(
    'query' => (function(Executor): Builder<TFields, TUser, TUserRelations>),
    'password' => MemberOf<TFields, Column<string>>,
    'lookup' => vec<MemberOf<TFields, NamedColumn>>,
);

final class EloquentUserProvider<TFields, TUser as nonnull, TUserRelations>
    implements UserProvider<TUser> {
    private string $identifierColumn;
    private string $passwordColumn;
    private keyset<string> $lookupColumns = keyset[];
    private ?(function(Builder<TFields, TUser, TUserRelations>): void)
        $queryCallback = null;

    public function __construct(
        private Executor $connection,
        private Hasher $hasher,
        private EloquentUserProviderConfig<TFields, TUser, TUserRelations>
            $config,
    ) {
        $query = $this->baseQuery();
        $model = $query->getModel();
        invariant(
            $model is Model<_, _, _, _, _>,
            'The auth query must return an Eloquent model',
        );
        $keys = $model->getPersistenceKeyColumns();
        invariant(
            C\count($keys) === 1 && $keys === $query::PRIMARY_KEY,
            'Eloquent authentication requires a single persisted primary key',
        );
        $this->identifierColumn = $keys[0];
        $password = $config['password']->name();
        invariant(
            $password !== $this->identifierColumn &&
                C\contains($query::UPDATE_FIELDS, $password) &&
                !C\contains_key($query::ENCRYPTED, $password),
            'The password must be a writable unencrypted model column',
        );
        $this->passwordColumn = $password;
        foreach ($config['lookup'] as $column) {
            $name = $column->name();
            invariant(
                $name !== $password &&
                    !Str\contains($name, 'password') &&
                    C\contains($query::FIELDS, $name) &&
                    !C\contains_key($query::ENCRYPTED, $name),
                'Invalid Eloquent authentication lookup column',
            );
            $this->lookupColumns[] = $name;
        }
    }

    private function baseQuery(): Builder<TFields, TUser, TUserRelations> {
        $factory = $this->config['query'];
        $query = $factory($this->connection);
        $model = $query->getModel();
        invariant(
            $model is Model<_, _, _, _, _>,
            'The auth query must return an Eloquent model',
        );
        /* HAKANA_IGNORE[StrictObjectEquality] Auth writes and commit callbacks must use the same executor. */
        $matches = $model->getConnection() === $this->connection;
        invariant(
            $matches,
            'The Eloquent auth query must use the configured executor',
        );
        return $query;
    }

    private function newModelQuery(): Builder<TFields, TUser, TUserRelations> {
        $query = $this->baseQuery()->useWritePdo();
        $callback = $this->queryCallback;
        if ($callback is nonnull) $callback($query);
        return $query;
    }

    public function createModel(): TUser {
        return $this->baseQuery()->getModel();
    }

    public function getModel(): classname<TUser> {
        return \get_class($this->createModel());
    }

    public function getHasher(): Hasher {
        return $this->hasher;
    }

    public function setHasher(Hasher $hasher): this {
        $this->hasher = $hasher;
        return $this;
    }

    public function getQueryCallback(): ?(function(
        Builder<TFields, TUser, TUserRelations>,
    ): void) {
        return $this->queryCallback;
    }

    public function withQuery(
        ?(function(
            Builder<TFields, TUser, TUserRelations>,
        ): void) $queryCallback = null,
    ): this {
        $this->queryCallback = $queryCallback;
        return $this;
    }

    public static function identifier(TUser $user): string {
        invariant(
            $user is Model<_, _, _, _, _>,
            'An Eloquent user must be a model',
        );
        $keys = $user->getPersistenceKeyColumns();
        invariant(
            C\count($keys) === 1,
            'Eloquent authentication requires a single persisted primary key',
        );
        $identifier = $user->getRawOriginal()[$keys[0]] ?? null;
        invariant(
            $user->exists && $identifier is arraykey && $identifier !== '',
            'An Eloquent user must have a persisted identifier',
        );
        return (string)$identifier;
    }

    public async function retrieveById(string $identifier): Awaitable<?TUser> {
        if ($identifier === '') return null;
        $user = await $this->newModelQuery()
            ->whereRaw(Sql::compare(
                $this->identifierColumn,
                Comparison::EQ,
                $identifier,
            ))
            ->first();
        return $user is nonnull && self::identifier($user) === $identifier
            ? $user
            : null;
    }

    public async function retrieveByCredentials(
        dict<string, string> $credentials,
    ): Awaitable<?TUser> {
        $predicates = vec[];
        foreach ($credentials as $name => $value) {
            if ($name === 'password') continue;
            if (!C\contains($this->lookupColumns, $name)) return null;
            $predicates[] = Sql::compare($name, Comparison::EQ, $value);
        }
        if (C\is_empty($predicates)) return null;
        $models = await $this->newModelQuery()
            ->whereRaw(Sql::allOf($predicates))
            ->limit(2)
            ->get();
        return C\count($models) === 1 ? $models[0] : null;
    }

    private function storedPassword(TUser $user): ?string {
        if (!($user is Model<_, _, _, _, _>) || !$user->exists) return null;
        $value = $user->getRawOriginal()[$this->passwordColumn] ?? null;
        return $value is string ? $value : null;
    }

    public async function validateCredentials(
        TUser $user,
        dict<string, string> $credentials,
    ): Awaitable<bool> {
        $plain = $credentials['password'] ?? null;
        $hashed = $this->storedPassword($user);
        return $plain is nonnull &&
            $hashed is nonnull &&
            $this->getHasher()->check($plain, $hashed);
    }

    public async function rehashPasswordIfRequired(
        TUser $user,
        dict<string, string> $credentials,
        bool $force = false,
    ): Awaitable<void> {
        $plain = $credentials['password'] ?? null;
        $hashed = $this->storedPassword($user);
        $hasher = $this->getHasher();
        if (
            !($user is Model<_, _, _, _, _>) ||
            $plain is null ||
            $hashed is null ||
            (!$force && !$hasher->needsRehash($hashed)) ||
            !$hasher->check($plain, $hashed)
        ) return;

        $values = await $this->newModelQuery()->compareAndUpdateColumn(
            $this->config['password'],
            self::identifier($user),
            $hashed,
            $hasher->make($plain),
        );
        if (
            $values is null
        ) throw new HttpError(401, 'Credentials changed during authentication');
        $database = $this->connection;
        $active = $database is TransactionAwareExecutor
            ? $database->currentTransaction()
            : null;
        if ($active is nonnull)
            $active->afterCommit(async () ==> {
                $user->syncStoredAttributes($values);
            });
        else $user->syncStoredAttributes($values);
    }
}
