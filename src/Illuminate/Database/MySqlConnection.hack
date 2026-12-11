namespace Illuminate\Database;

use namespace HH\Lib\{Regex, Str};

/**
 * Laravel's MySqlConnection. insert() does not record the last insert id,
 * since the result carries none; getLastInsertId() asks the server.
 * olap() asks the server for its version (outside any pretend), where
 * Laravel reads the PDO attribute, to tell whether it is Vitess.
 */
<<__Sealed(MariaDbConnection::class)>>
class MySqlConnection extends Connection {
    <<__Override>>
    public function getDriverTitle(): string {
        return 'MySQL';
    }

    <<__Override>>
    protected function isUniqueConstraintError(\Throwable $exception): bool {
        return parent::isUniqueConstraintError($exception) ||
            Regex\matches(
                $exception->getMessage(),
                re'#Integrity constraint violation: 1062#i',
            );
    }

    <<__Override>>
    protected function parseUniqueConstraintViolation(
        \Throwable $exception,
    ): shape('columns' => vec<string>, 'index' => ?string) {
        $matches = Regex\first_match(
            $exception->getMessage(),
            re"#Duplicate entry '.*?' for key '(?:.*?\.)?(.+?)'#i",
        );
        return shape('columns' => vec[], 'index' => $matches[1] ?? null);
    }

    // The id the last INSERT on this connection generated.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function getLastInsertId(): Awaitable<?int> {
        $id = await $this->scalar(\Hacklar\Sql::raw('SELECT LAST_INSERT_ID()'));
        return $id is null ? null : \Hacklar\Value::integer($id);
    }

    // Runs $callback with Vitess's OLAP workload, then back to OLTP; other
    // servers just run it.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function olap<T>(
        (function(MySqlConnection): Awaitable<T>) $callback,
    ): Awaitable<T> {
        if (!await $this->withoutPretending(() ==> $this->isVitess()))
            return await $callback($this);
        await $this->setWorkload('olap');
        try {
            return await $callback($this);
        } finally {
            await $this->setWorkload('oltp');
        }
    }

    // Sets the Vitess workload on the write and read connections.
    protected async function setWorkload(string $workload): Awaitable<void> {
        $query = \Hacklar\Sql::raw('set workload = ')
            ->then(\Hacklar\Sql::literal($workload));
        $pretending = $this->pretending();
        await $this->execute($query);
        $reader = $this->readPdo;
        if (!$pretending && $reader is nonnull) await $reader->execute($query);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function isMaria(): Awaitable<bool> {
        $version = await parent::getServerVersion();
        return Str\contains($version, 'MariaDB');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function isVitess(): Awaitable<bool> {
        $version = Str\lowercase(await parent::getServerVersion());
        return Str\contains($version, 'vitess') ||
            Str\contains($version, 'planetscale');
    }

    <<__Override>>
    public async function getServerVersion(): Awaitable<string> {
        $version = await parent::getServerVersion();
        return Str\contains($version, 'MariaDB')
            ? \Illuminate\Support\Str::between($version, '5.5.5-', '-MariaDB')
            : $version;
    }

    // The executed GTID set; it needs log_bin and gtid_mode on.
    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public async function getLastCommitId(): Awaitable<string> {
        $gtid = await $this->selectOne(\Hacklar\Sql::raw(
            'select @@log_bin as log_bin, @@global.gtid_mode as mode, @@global.gtid_executed as executed',
        ));
        $logBin = $gtid['log_bin'] ?? null;
        if (
            $logBin is null ||
            $logBin === 0 ||
            $logBin === '0' ||
            ($gtid['mode'] ?? null) !== 'ON'
        )
            throw new \RuntimeException(
                "The MySQL configuration 'log_bin = ON' and 'gtid_mode = ON' are required to retrieve the last commit ID.",
            );
        $executed = $gtid['executed'] ?? null;
        return $executed is string ? $executed : '';
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public async function mergeCommitIds(
        vec<string> $values,
    ): Awaitable<string> {
        if ($values === vec[])
            throw
                new \RuntimeException("The list of commit IDs can't be empty.");
        $merged = await $this->scalar(
            \Hacklar\Sql::raw('select gtid_subtract(')
                ->then(\Hacklar\Sql::value(Str\join($values, ',')))
                ->then(\Hacklar\Sql::raw(', ')->then(\Hacklar\Sql::literal('')))
                ->then(\Hacklar\Sql::raw(')')),
        );
        return (string)$merged;
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public async function hasCommitId(
        string $value,
        int $wait = 0,
    ): Awaitable<bool> {
        if ($wait <= 0) {
            $subset = await $this->scalar(
                \Hacklar\Sql::raw('select gtid_subset(')
                    ->then(\Hacklar\Sql::value($value))
                    ->then(\Hacklar\Sql::raw(', @@global.gtid_executed)')),
            );
            return $subset is nonnull &&
                $subset !== 0 &&
                $subset !== '0' &&
                $subset !== false;
        }
        $result = await $this->scalar(
            \Hacklar\Sql::raw('select wait_for_executed_gtid_set(')
                ->then(\Hacklar\Sql::value($value))
                ->then(\Hacklar\Sql::raw(', '))
                ->then(\Hacklar\Sql::value($wait))
                ->then(\Hacklar\Sql::raw(')')),
        );
        return (int)$result === 0;
    }

    <<__Override>>
    protected function getDefaultQueryGrammar(): Query\Grammars\Grammar {
        return (new Query\Grammars\MySqlGrammar($this))
            ->setTablePrefix($this->tablePrefix);
    }

    <<__Override>>
    public function getSchemaBuilder(): Schema\Builder {
        return new Schema\MySqlBuilder($this);
    }

    <<__Override>>
    protected function getDefaultSchemaGrammar(): Schema\Grammars\Grammar {
        return new Schema\Grammars\MySqlGrammar(shape(
            'prefix' => $this->tablePrefix,
        ));
    }

    <<__Override>>
    public function getSchemaState(): Schema\SchemaState {
        return new Schema\MySqlSchemaState($this);
    }

    <<__Override>>
    protected function getDefaultPostProcessor(): Query\Processors\Processor {
        return new Query\Processors\MySqlProcessor();
    }
}
