namespace Illuminate\Support\Traits;

use namespace HH\Lib\{C, Dict, Regex, Str};

// Laravel's parsing of SQL Server DSN strings ("sqlsrv:Server=...;...")
// into database configuration options.
trait ParsesSqlServerConfigurationUrls {
    // The SQL Server DSN option aliases.
    protected static dict<string, string> $sqlServerDsnOptionAliases = dict[
        'app' => 'appname',
        'authentication' => 'authentication',
        'columnencryption' => 'column_encryption',
        'connectionpooling' => 'pooling',
        'encrypt' => 'encrypt',
        'keystoreauthentication' => 'key_store_authentication',
        'keystoreprincipalid' => 'key_store_principal_id',
        'keystoresecret' => 'key_store_secret',
        'logintimeout' => 'login_timeout',
        'multipleactiveresultsets' => 'multiple_active_result_sets',
        'multisubnetfailover' => 'multi_subnet_failover',
        'transactionisolation' => 'transaction_isolation',
        'trustservercertificate' => 'trust_server_certificate',
    ];

    // Determine if the given value is a SQL Server DSN.
    protected function isSqlServerDsn(string $url): bool {
        return Regex\matches($url, re'#^sqlsrv:(?!//)#i');
    }

    // Parse a SQL Server DSN into a database configuration.
    protected function parseSqlServerDsnConfiguration(
        dict<string, mixed> $config,
        string $dsn,
    ): dict<string, mixed> {
        $options = $this->parseSqlServerDsnOptions($dsn);

        list($host, $port) =
            $this->parseSqlServerDsnServer($options['server'] ?? null);

        if (C\contains_key($options, 'applicationintent')) {
            unset($config['readonly']);
        }

        return Dict\merge(
            $config,
            $this->getSqlServerDsnConfigurationOptions($options),
            Dict\filter_nulls(dict[
                'driver' => 'sqlsrv',
                'database' => $options['database'] ?? null,
                'host' => $host,
                'port' => $port,
            ]),
        );
    }

    // Get the database configuration options from a SQL Server DSN.
    protected function getSqlServerDsnConfigurationOptions(
        dict<string, string> $options,
    ): dict<string, mixed> {
        $configuration = dict[];

        foreach (self::$sqlServerDsnOptionAliases as $option => $alias) {
            if (C\contains_key($options, $option)) {
                $configuration[$alias] = $options[$option];
            }
        }

        foreach (
            vec['connectionpooling', 'multipleactiveresultsets'] as $option
        ) {
            if (C\contains_key($options, $option)) {
                $configuration[self::$sqlServerDsnOptionAliases[$option]] =
                    self::filterBoolean($options[$option]) ?? $options[$option];
            }
        }

        if (Str\lowercase($options['applicationintent'] ?? '') === 'readonly') {
            $configuration['readonly'] = true;
        }

        return $configuration;
    }

    // Parse the options from a SQL Server DSN.
    protected function parseSqlServerDsnOptions(
        string $dsn,
    ): dict<string, string> {
        $matches = Regex\every_match(
            Str\strip_prefix($dsn, 'sqlsrv:'),
            re'#(?:^|;)\s*([^=;]+?)\s*=\s*(\{(?:[^}]|}})*\}|[^;]*)#',
        );

        $options = dict[];

        foreach ($matches as $match) {
            $value = Str\trim($match[2]);

            if (Str\starts_with($value, '{') && Str\ends_with($value, '}')) {
                $value = Str\replace(
                    Str\slice($value, 1, Str\length($value) - 2),
                    '}}',
                    '}',
                );
            }

            $options[Str\lowercase(Str\trim($match[1]))] = $value;
        }

        return $options;
    }

    // Parse the host and port from a SQL Server DSN Server option.
    protected function parseSqlServerDsnServer(
        ?string $server,
    ): (?string, ?int) {
        if ($server is null) {
            return tuple(null, null);
        }

        $matches = Regex\first_match($server, re'/^(.*),\s*(\d+)$/');
        if ($matches is nonnull) {
            return tuple(Str\trim($matches[1]), (int)$matches[2]);
        }

        return tuple($server, null);
    }

    // PHP's filter_var with FILTER_VALIDATE_BOOLEAN and
    // FILTER_NULL_ON_FAILURE.
    private static function filterBoolean(string $value): ?bool {
        $value = Str\lowercase(Str\trim($value));
        if (C\contains(vec['1', 'true', 'on', 'yes'], $value)) return true;
        if (C\contains(vec['0', 'false', 'off', 'no', ''], $value))
            return false;
        return null;
    }
}
