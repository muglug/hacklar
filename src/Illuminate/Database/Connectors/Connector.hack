namespace Illuminate\Database\Connectors;

use type Illuminate\Database\ConnectionConfig;

/**
 * Laravel's base Connector. createConnection() opens a PDO handle, which
 * the SQLite connector uses; the MySQL connector opens HHVM's async
 * client instead, so the PDO options apply to SQLite only. A connection
 * that fails with a lost-connection error is tried once more.
 */
abstract class Connector {
    use \Illuminate\Database\DetectsLostConnections;

    protected dict<int, mixed> $options = dict[
        \PDO::ATTR_CASE => \PDO::CASE_NATURAL,
        \PDO::ATTR_ERRMODE => \PDO::ERRMODE_EXCEPTION,
        \PDO::ATTR_ORACLE_NULLS => \PDO::NULL_NATURAL,
        \PDO::ATTR_STRINGIFY_FETCHES => false,
        \PDO::ATTR_EMULATE_PREPARES => false,
    ];

    public function createConnection(
        string $dsn,
        ConnectionConfig $config,
        dict<int, mixed> $options,
    ): \PDO {
        $username = static::stringOption($config, 'username');
        $password = static::stringOption($config, 'password');
        try {
            return $this->createPdoConnection(
                $dsn,
                $username,
                $password,
                $options,
            );
        } catch (\Exception $e) {
            return $this->tryAgainIfCausedByLostConnection(
                $e,
                $dsn,
                $username,
                $password,
                $options,
            );
        }
    }

    protected function createPdoConnection(
        string $dsn,
        ?string $username,
        ?string $password,
        dict<int, mixed> $options,
    ): \PDO {
        $pdo = new \PDO($dsn, $username ?? '', $password ?? '');
        foreach ($options as $attribute => $value)
            $pdo->setAttribute($attribute, $value);
        return $pdo;
    }

    protected function tryAgainIfCausedByLostConnection(
        \Throwable $e,
        string $dsn,
        ?string $username,
        ?string $password,
        dict<int, mixed> $options,
    ): \PDO {
        if ($this->causedByLostConnection($e))
            return $this->createPdoConnection(
                $dsn,
                $username,
                $password,
                $options,
            );
        throw $e;
    }

    // The default PDO options, overridden by the configured ones.
    public function getOptions(ConnectionConfig $config): dict<int, mixed> {
        $configured = $config['options'] ?? null;
        $options = $this->options;
        if ($configured is KeyedContainer<_, _>) {
            foreach ($configured as $attribute => $value)
                if ($attribute is int) $options[$attribute] = $value;
        }
        return $options;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getDefaultOptions(): dict<int, mixed> {
        return $this->options;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setDefaultOptions(dict<int, mixed> $options): void {
        $this->options = $options;
    }

    // PHP's truthiness for a configuration value.
    protected static function truthy(mixed $value): bool {
        if ($value is bool) return $value;
        if ($value is int) return $value !== 0;
        if ($value is string) return $value !== '' && $value !== '0';
        return $value is nonnull;
    }

    // A configuration value as a string, or null when unset.
    protected static function stringOption(
        ConnectionConfig $config,
        string $key,
    ): ?string {
        $value = $config[$key] ?? null;
        if ($value is null) return null;
        if ($value is string) return $value;
        if ($value is int || $value is float) return (string)$value;
        if ($value is bool) return $value ? '1' : '0';
        return null;
    }
}
