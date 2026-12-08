namespace Illuminate\Database;

use namespace HH\Lib\{Str, Vec};

/**
 * Laravel's MariaDbConnection. Commit ids are MariaDB GTIDs, read from
 * gtid_binlog_pos and waited for with MASTER_GTID_WAIT.
 */
final class MariaDbConnection extends MySqlConnection {
    <<__Override>>
    public function getDriverTitle(): string {
        return 'MariaDB';
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public async function isMaria(): Awaitable<bool> {
        return true;
    }

    <<__Override>>
    public async function getServerVersion(): Awaitable<string> {
        $version = await parent::getServerVersion();
        return Str\contains($version, 'MariaDB')
            ? \Illuminate\Support\Str::between($version, '5.5.5-', '-MariaDB')
            : $version;
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public async function getLastCommitId(): Awaitable<?string> {
        $gtid = await $this->selectOne(\Hacklar\Sql::raw(
            'select @@log_bin as log_bin, @@global.gtid_binlog_pos as executed',
        ));
        $logBin = $gtid['log_bin'] ?? null;
        if ($logBin is null || $logBin === 0 || $logBin === '0')
            throw new \RuntimeException(
                "The MariaDB configuration 'log_bin = ON' is required to retrieve the last commit ID.",
            );
        $executed = $gtid['executed'] ?? null;
        return $executed is string ? $executed : null;
    }

    // Keeps the highest sequence number per domain and server.
    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public async function mergeCommitIds(
        vec<string> $values,
    ): Awaitable<string> {
        if ($values === vec[])
            throw
                new \RuntimeException("The list of commit IDs can't be empty.");
        return Str\join($this->parseCommitIds($values), ',');
    }

    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public async function hasCommitId(
        string $value,
        int $wait = 0,
    ): Awaitable<bool> {
        $result = await $this->scalar(
            \Hacklar\Sql::raw('select master_gtid_wait(')
                ->then(\Hacklar\Sql::value($value))
                ->then(\Hacklar\Sql::raw(', '))
                ->then(\Hacklar\Sql::value($wait <= 0 ? 0 : $wait))
                ->then(\Hacklar\Sql::raw(')')),
        );
        return (int)$result === 0;
    }

    protected function parseCommitIds(vec<string> $values): vec<string> {
        $highest = dict[];
        foreach ($values as $value) {
            foreach (Str\split($value, ',') as $gtid) {
                $gtid = Str\trim($gtid);
                if ($gtid === '') continue;
                $parts = Str\split($gtid, '-');
                if (\HH\Lib\C\count($parts) !== 3) continue;
                $key = $parts[0].'-'.$parts[1];
                $sequence = (int)$parts[2];
                if ($sequence > ($highest[$key] ?? -1))
                    $highest[$key] = $sequence;
            }
        }
        return Vec\map_with_key(
            $highest,
            ($key, $sequence) ==> $key.'-'.$sequence,
        );
    }

    <<__Override>>
    protected function getDefaultQueryGrammar(): Query\Grammars\Grammar {
        return (new Query\Grammars\MariaDbGrammar($this))
            ->setTablePrefix($this->tablePrefix);
    }

    <<__Override>>
    public function getSchemaBuilder(): Schema\Builder {
        return new Schema\MariaDbBuilder($this);
    }

    <<__Override>>
    protected function getDefaultSchemaGrammar(): Schema\Grammars\Grammar {
        return new Schema\Grammars\MariaDbGrammar(shape(
            'prefix' => $this->tablePrefix,
        ));
    }

    <<__Override>>
    public function getSchemaState(): Schema\SchemaState {
        return new Schema\MariaDbSchemaState($this);
    }

    <<__Override>>
    protected function getDefaultPostProcessor(): Query\Processors\Processor {
        return new Query\Processors\MariaDbProcessor();
    }
}
