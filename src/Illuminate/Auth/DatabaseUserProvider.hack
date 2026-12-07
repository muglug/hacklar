namespace Illuminate\Auth;

use namespace HH\Lib\{C, Str};
use type Hacklar\{Comparison, Dialect, Executor, HttpError, Sql, Writes};
use type Illuminate\Contracts\Auth\UserProvider;
use type Illuminate\Contracts\Hashing\Hasher;

type DatabaseUserProviderConfig = shape(
    'table' => string,
    ?'identifier' => string,
    ?'password' => string,
    ?'lookup' => keyset<string>,
);

final class DatabaseUserProvider implements UserProvider<GenericUser> {
    private keyset<string> $lookup;

    public function __construct(
        private Executor $connection,
        private Hasher $hasher,
        private string $table,
        private string $identifier = 'id',
        private string $password = 'password',
        ?keyset<string> $lookup = null,
    ) {
        $this->lookup = $lookup ?? keyset[$identifier, 'email'];
        Sql::identifier($table);
        Sql::identifier($identifier);
        Sql::identifier($password);
        invariant(
            $identifier !== $password,
            'User identifier and password columns must differ',
        );
        foreach ($this->lookup as $column) {
            Sql::identifier($column);
            invariant(
                $column !== $password && !Str\contains($column, 'password'),
                'Password columns cannot be used as lookup criteria',
            );
        }
    }

    public async function retrieveById(
        string $identifier,
    ): Awaitable<?GenericUser> {
        if ($identifier === '') return null;
        $user = await $this->lookup(vec[
            Sql::compare($this->identifier, Comparison::EQ, $identifier),
        ]);
        return $user?->getAuthIdentifier() === $identifier ? $user : null;
    }

    public async function retrieveByCredentials(
        dict<string, string> $credentials,
    ): Awaitable<?GenericUser> {
        $where = vec[];
        foreach ($credentials as $column => $value) {
            if ($column === 'password') continue;
            if (!C\contains($this->lookup, $column))
                return null;
            $where[] = Sql::compare($column, Comparison::EQ, $value);
        }
        return await $this->lookup($where);
    }

    private async function lookup(vec<Sql> $where): Awaitable<?GenericUser> {
        if (C\is_empty($where)) return null;
        $query = Sql::raw('SELECT * FROM ')
            ->then(Sql::identifier($this->table))
            ->then(Sql::raw(' WHERE '))
            ->then(Sql::allOf($where))
            ->then(Sql::raw(' LIMIT 2'));
        $rows = (await $this->connection->execute($query))['rows'];
        return $this->getGenericUser(C\count($rows) === 1 ? $rows[0] : null);
    }

    // Wraps a row in a GenericUser; rows without an identifier are skipped.
    protected function getGenericUser(?\HackCompat\RawRow $user): ?GenericUser {
        if ($user is null) return null;
        $id = $user[$this->identifier] ?? null;
        if (!($id is arraykey) || $id === '') return null;
        return new GenericUser($user, $this->identifier, $this->password);
    }

    public async function validateCredentials(
        GenericUser $user,
        dict<string, string> $credentials,
    ): Awaitable<bool> {
        $plain = $credentials['password'] ?? null;
        $hashed = $user->getAuthPassword();
        return $plain is nonnull &&
            $hashed is nonnull &&
            $this->hasher->check($plain, $hashed);
    }

    public async function rehashPasswordIfRequired(
        GenericUser $user,
        dict<string, string> $credentials,
        bool $force = false,
    ): Awaitable<void> {
        $plain = $credentials['password'] ?? null;
        $hashed = $user->getAuthPassword();
        if (
            $plain is null ||
            $hashed is null ||
            (!$force && !$this->hasher->needsRehash($hashed)) ||
            !$this->hasher->check($plain, $hashed)
        ) return;

        $column = Sql::identifier($this->password);
        // The compare-and-swap must compare password hashes case-sensitively.
        $passwordMatch = $this->connection->dialect() === Dialect::MYSQL
            ? Sql::raw('BINARY ')->then($column)
            : $column->then(Sql::raw(' COLLATE BINARY'));
        $where = Sql::allOf(vec[
            Sql::compare(
                $this->identifier,
                Comparison::EQ,
                $user->getAuthIdentifier(),
            ),
            $passwordMatch->then(Sql::raw(' = '))->then(Sql::value($hashed)),
        ]);
        $result = await $this->connection->execute(
            Sql::raw('UPDATE ')->then(Sql::identifier($this->table))
                ->then(Sql::raw(' SET '))
                ->then(Writes::assignments(
                    dict[$this->password => $this->hasher->make($plain)],
                ))
                ->then(Sql::raw(' WHERE '))
                ->then($where),
        );
        if ($result['affected'] !== 1)
            throw
                new HttpError(401, 'Credentials changed during authentication');
    }
}
