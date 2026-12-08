namespace Illuminate\Database\Console;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Console\Application as Artisan;

/**
 * Laravel's db: replaces the process with the connection's command-line
 * client (mysql, mariadb or sqlite3), as Laravel runs it on the terminal.
 * Connection settings are given by connection name, with Laravel's keys
 * (driver, host, port, username, password, database, unix_socket,
 * charset); read and write sub-configurations, URLs and pooled connections
 * are not offered. Laravel picks the client's argument builder by driver
 * name; here a match does.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class DbCommand extends \Illuminate\Console\Command {
    public function __construct(
        protected dict<string, dict<string, string>> $connections,
        protected string $default = 'default',
    ) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'db [CONNECTION]',
            0,
            1,
            dict[],
            $input ==> {
                $this->setInput($input);
                return $this->handle();
            },
        );
    }

    public async function handle(): Awaitable<void> {
        $connection = $this->getConnection();
        if (
            !C\contains_key($connection, 'host') &&
            ($connection['driver'] ?? '') !== 'sqlite'
        ) {
            await \HackCompat\Console\Components::error(
                $this->getOutput(),
                'No host specified for this database connection.',
            );
            $this->fail('No host specified for this database connection.');
        }
        $command = $this->getCommand($connection);
        $environment = dict[];
        foreach ((\HH\global_get('_ENV') as dict<_, _>) as $name => $value) {
            if ($name is string && $value is string)
                $environment[$name] = $value;
        }
        \pcntl_exec(
            '/usr/bin/env',
            Vec\concat(vec[$command], $this->commandArguments($connection)),
            Dict\merge($environment, $this->commandEnvironment($connection)),
        );
        $this->fail($command.' not found in path.');
    }

    public function getConnection(): dict<string, string> {
        $name = $this->argument(0) ?? $this->default;
        $connection = $this->connections[$name] ?? null;
        if ($connection is null || C\is_empty($connection))
            throw new \UnexpectedValueException(
                'Invalid database connection ['.$name.'].',
            );
        return $connection;
    }

    public function commandArguments(
        dict<string, string> $connection,
    ): vec<string> {
        switch ($connection['driver'] ?? '') {
            case 'mysql':
                return $this->getMysqlArguments($connection);
            case 'mariadb':
                return $this->getMariaDbArguments($connection);
            case 'sqlite':
                return $this->getSqliteArguments($connection);
            default:
                throw new \UnexpectedValueException(
                    'Unsupported database driver ['.
                    ($connection['driver'] ?? '').
                    '].',
                );
        }
    }

    public function commandEnvironment(
        dict<string, string> $connection,
    ): dict<string, string> {
        switch ($connection['driver'] ?? '') {
            case 'mysql':
                return $this->getMysqlEnvironment($connection);
            case 'mariadb':
                return $this->getMariaDbEnvironment($connection);
            default:
                return dict[];
        }
    }

    public function getCommand(dict<string, string> $connection): string {
        $driver = $connection['driver'] ?? '';
        $command = dict[
            'mysql' => 'mysql',
            'mariadb' => 'mariadb',
            'sqlite' => 'sqlite3',
        ][$driver] ??
            null;
        if ($command is null)
            throw new \UnexpectedValueException(
                'Unsupported database driver ['.$driver.'].',
            );
        return $command;
    }

    protected function getMysqlArguments(
        dict<string, string> $connection,
    ): vec<string> {
        return Vec\concat(
            vec[
                '--host='.($connection['host'] ?? ''),
                '--port='.($connection['port'] ?? ''),
                '--user='.($connection['username'] ?? ''),
            ],
            $this->getOptionalArguments(
                dict[
                    'unix_socket' =>
                        '--socket='.($connection['unix_socket'] ?? ''),
                    'charset' => '--default-character-set='.
                        ($connection['charset'] ?? ''),
                ],
                $connection,
            ),
            vec[$connection['database'] ?? ''],
        );
    }

    protected function getMariaDbArguments(
        dict<string, string> $connection,
    ): vec<string> {
        return $this->getMysqlArguments($connection);
    }

    protected function getSqliteArguments(
        dict<string, string> $connection,
    ): vec<string> {
        return vec[$connection['database'] ?? ''];
    }

    protected function getMysqlEnvironment(
        dict<string, string> $connection,
    ): dict<string, string> {
        $password = $connection['password'] ?? '';
        return $password === '' ? dict[] : dict['MYSQL_PWD' => $password];
    }

    protected function getMariaDbEnvironment(
        dict<string, string> $connection,
    ): dict<string, string> {
        return $this->getMysqlEnvironment($connection);
    }

    // The arguments whose settings are present and not empty.
    protected function getOptionalArguments(
        dict<string, string> $arguments,
        dict<string, string> $connection,
    ): vec<string> {
        return vec(Dict\filter_with_key(
            $arguments,
            ($key, $_) ==> ($connection[$key] ?? '') !== '',
        ));
    }
}
