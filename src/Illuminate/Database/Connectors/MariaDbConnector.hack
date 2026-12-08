namespace Illuminate\Database\Connectors;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Database\ConnectionConfig;

final class MariaDbConnector extends MySqlConnector {
    <<__Override>>
    protected async function getSqlMode(
        \Hacklar\Driver $_connection,
        ConnectionConfig $config,
    ): Awaitable<?string> {
        $modes = $config['modes'] ?? null;
        if ($modes is Traversable<_>)
            return Str\join(Vec\map($modes, $mode ==> (string)$mode), ',');
        if (!C\contains_key($config, 'strict')) return null;
        if (!static::truthy($config['strict'] ?? null))
            return 'NO_ENGINE_SUBSTITUTION';
        return
            'ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION';
    }
}
