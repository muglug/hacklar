namespace Illuminate\Database\Connectors\Concerns;

use namespace HH\Lib\Dict;
use type Illuminate\Database\ConnectionConfig;

/**
 * Laravel's ConfiguresPooledConnections: the "direct" endpoint beside a
 * transaction-pooled one. Only PostgreSQL has one, so for the supported
 * drivers hasDirectConnection() is false; the PostgreSQL-only pooler
 * checks (ensurePooledPostgresIsProperlyConfigured, withEmulatedPrepares)
 * are left out.
 */
trait ConfiguresPooledConnections {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getDirectConfig(
        ConnectionConfig $config,
    ): ConnectionConfig {
        $direct = $config['direct'] ?? null;
        $merge = dict[];
        if ($direct is KeyedContainer<_, _>) {
            foreach ($direct as $key => $value)
                $merge[(string)$key] = $value;
        }
        return $this->mergeDirectConfig($config, $merge);
    }

    protected function mergeDirectConfig(
        ConnectionConfig $config,
        ConnectionConfig $merge,
    ): ConnectionConfig {
        $direct = Dict\filter_keys(
            Dict\merge($config, $merge),
            $key ==> !\HH\Lib\C\contains(
                vec[
                    'read',
                    'write',
                    'direct',
                    'pooled',
                    'connect_via_database',
                    'connect_via_port',
                ],
                $key,
            ),
        );
        $options = $direct['options'] ?? null;
        $resolved = dict[];
        if ($options is KeyedContainer<_, _>) {
            foreach ($options as $attribute => $value)
                if ($attribute is int) $resolved[$attribute] = $value;
        }
        $mergeOptions = $merge['options'] ?? null;
        if (
            !(
                $mergeOptions is KeyedContainer<_, _> &&
                \HH\Lib\C\contains_key(
                    $mergeOptions,
                    \PDO::ATTR_EMULATE_PREPARES,
                )
            )
        ) $resolved[\PDO::ATTR_EMULATE_PREPARES] = false;
        $direct['options'] = $resolved;
        return $direct;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function hasDirectConnection(ConnectionConfig $config): bool {
        return ($config['driver'] ?? null) === 'pgsql' &&
            ($config['direct'] ?? null) is nonnull;
    }
}
