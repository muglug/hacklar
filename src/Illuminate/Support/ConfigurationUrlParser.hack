namespace Illuminate\Support;

use namespace HH\Lib\{C, Dict, Regex, Str, Vec};

// A database configuration array, or just its URL.
case type ConfigurationUrlParserConfig = string | dict<string, mixed>;

/**
 * Laravel's Illuminate\Support\ConfigurationUrlParser: hydrates database
 * (and Redis) configuration options from a configuration URL.
 */
final class ConfigurationUrlParser {
    use \Illuminate\Support\Traits\ParsesSqlServerConfigurationUrls;

    // The drivers aliases map.
    private static dict<string, string> $driverAliases = dict[
        'mssql' => 'sqlsrv',
        'mysql2' => 'mysql', // RDS
        'postgres' => 'pgsql',
        'postgresql' => 'pgsql',
        'sqlite3' => 'sqlite',
        'redis' => 'tcp',
        'rediss' => 'tls',
        'valkey' => 'tcp',
        'valkeys' => 'tls',
    ];

    // Parse the database configuration, hydrating options using a database
    // configuration URL if possible.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function parseConfiguration(
        ConfigurationUrlParserConfig $config,
    ): dict<string, mixed> {
        if ($config is string) {
            $config = dict['url' => $config];
        }

        $url = $config['url'] ?? null;
        unset($config['url']);

        if (!($url is string) || $url === '' || $url === '0') {
            return $config;
        }

        if ($this->isSqlServerDsn($url)) {
            return $this->parseSqlServerDsnConfiguration($config, $url);
        }

        $rawComponents = $this->parseUrl($url);

        $decodedComponents = Dict\map(
            $rawComponents,
            $component ==> $this->parseStringsToNativeTypes(
                \rawurldecode((string)$component),
            ),
        );

        return Dict\merge(
            $config,
            $this->getPrimaryOptions($decodedComponents),
            $this->getQueryOptions($rawComponents),
        );
    }

    // Get the primary database connection options.
    protected function getPrimaryOptions(
        dict<string, mixed> $url,
    ): dict<string, mixed> {
        return Dict\filter_nulls(dict[
            'driver' => $this->getDriver($url),
            'database' => $this->getDatabase($url),
            'host' => $url['host'] ?? null,
            'port' => $url['port'] ?? null,
            'username' => $url['user'] ?? null,
            'password' => $url['pass'] ?? null,
        ]);
    }

    // Get the database driver from the URL.
    protected function getDriver(dict<string, mixed> $url): ?string {
        $alias = $url['scheme'] ?? null;

        if (!($alias is arraykey) || $alias === '' || $alias === 0) {
            return null;
        }

        $alias = (string)$alias;
        return self::$driverAliases[$alias] ?? $alias;
    }

    // Get the database name from the URL.
    protected function getDatabase(dict<string, mixed> $url): ?string {
        $path = $url['path'] ?? null;

        return $path is string && $path !== '' && $path !== '/'
            ? Str\slice($path, 1)
            : null;
    }

    // Get all of the additional database options from the query string.
    protected function getQueryOptions(
        dict<string, mixed> $url,
    ): dict<string, mixed> {
        $queryString = $url['query'] ?? null;

        if (!($queryString is string) || $queryString === '') {
            return dict[];
        }

        $query = dict[];

        \parse_str($queryString, inout $query);

        return Dict\pull_with_key(
            $query as KeyedContainer<_, _>,
            ($_, $value) ==>
                $this->parseStringsToNativeTypes(self::listsToVecs($value)),
            ($key, $_) ==> (string)$key,
        );
    }

    // parse_str builds "host[]=..." lists as dicts keyed 0, 1, ...; PHP
    // arrays are both, so those become vecs here.
    private static function listsToVecs(mixed $value): mixed {
        if (!($value is dict<_, _>)) {
            return $value;
        }
        $value = Dict\map($value, $item ==> self::listsToVecs($item));
        return Vec\keys($value) === Vec\range(0, C\count($value) - 1)
            ? vec($value)
            : $value;
    }

    // Parse the string URL to an array of components.
    protected function parseUrl(string $url): dict<string, mixed> {
        $url = Regex\replace($url, re'#^(sqlite3?):///#', '$1://null/');

        $parsedUrl = \parse_url($url);

        if ($parsedUrl === false) {
            throw new \InvalidArgumentException(
                'The database configuration URL is malformed.',
            );
        }

        return Dict\pull_with_key(
            $parsedUrl as KeyedContainer<_, _>,
            ($_, $value) ==> $value,
            ($key, $_) ==> (string)$key,
        );
    }

    // Convert string casted values to their native types.
    protected function parseStringsToNativeTypes(mixed $value): mixed {
        if ($value is vec<_>) {
            return Vec\map(
                $value,
                $item ==> $this->parseStringsToNativeTypes($item),
            );
        }

        if ($value is dict<_, _>) {
            return Dict\map(
                $value,
                $item ==> $this->parseStringsToNativeTypes($item),
            );
        }

        // HHVM decodes '' as null without an error; PHP fails to.
        if (!($value is string) || $value === '') {
            return $value;
        }

        $error = null;
        $parsedValue = \json_decode_with_error(
            $value,
            inout $error,
            true,
            512,
            \JSON_FB_HACK_ARRAYS,
        );

        if ($error is null) {
            return $parsedValue;
        }

        return $value;
    }

    // Get all of the current drivers' aliases.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function getDriverAliases(): dict<string, string> {
        return self::$driverAliases;
    }

    // Add the given driver alias to the driver aliases array.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function addDriverAlias(string $alias, string $driver): void {
        self::$driverAliases[$alias] = $driver;
    }
}
