namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Support\{
    ConfigurationUrlParser,
    ConfigurationUrlParserConfig,
};

/**
 * Port of laravel/framework tests/Support/ConfigurationUrlParserTest.php.
 * Every test and data set is ported. Associative arrays are dicts and
 * lists are vecs; the provider is an instance method.
 */
final class ConfigurationUrlParserTest extends TestCase {
    <<DataProvider('databaseUrls')>>
    public function testDatabaseUrlsAreParsed(
        ConfigurationUrlParserConfig $config,
        dict<string, mixed> $expectedOutput,
    ): void {
        self::assertEquals(
            $expectedOutput,
            (new ConfigurationUrlParser())->parseConfiguration($config),
        );
    }

    public function testDriversAliases(): void {
        self::assertEquals(
            dict[
                'mssql' => 'sqlsrv',
                'mysql2' => 'mysql',
                'postgres' => 'pgsql',
                'postgresql' => 'pgsql',
                'sqlite3' => 'sqlite',
                'redis' => 'tcp',
                'rediss' => 'tls',
                'valkey' => 'tcp',
                'valkeys' => 'tls',
            ],
            ConfigurationUrlParser::getDriverAliases(),
        );

        ConfigurationUrlParser::addDriverAlias(
            'some-particular-alias',
            'mysql',
        );

        self::assertEquals(
            dict[
                'mssql' => 'sqlsrv',
                'mysql2' => 'mysql',
                'postgres' => 'pgsql',
                'postgresql' => 'pgsql',
                'sqlite3' => 'sqlite',
                'redis' => 'tcp',
                'rediss' => 'tls',
                'valkey' => 'tcp',
                'valkeys' => 'tls',
                'some-particular-alias' => 'mysql',
            ],
            ConfigurationUrlParser::getDriverAliases(),
        );

        self::assertEquals(
            dict[
                'driver' => 'mysql',
            ],
            (new ConfigurationUrlParser())->parseConfiguration(
                'some-particular-alias://null',
            ),
        );
    }

    public function databaseUrls(): dict<string, vec<mixed>> {
        return dict[
            'simple URL' => vec[
                'mysql://foo:bar@localhost/baz',
                dict[
                    'driver' => 'mysql',
                    'username' => 'foo',
                    'password' => 'bar',
                    'host' => 'localhost',
                    'database' => 'baz',
                ],
            ],
            'simple URL with port' => vec[
                'mysql://foo:bar@localhost:134/baz',
                dict[
                    'driver' => 'mysql',
                    'username' => 'foo',
                    'password' => 'bar',
                    'host' => 'localhost',
                    'port' => 134,
                    'database' => 'baz',
                ],
            ],
            'sqlite relative URL with host' => vec[
                'sqlite://localhost/foo/database.sqlite',
                dict[
                    'database' => 'foo/database.sqlite',
                    'driver' => 'sqlite',
                    'host' => 'localhost',
                ],
            ],
            'sqlite absolute URL with host' => vec[
                'sqlite://localhost//tmp/database.sqlite',
                dict[
                    'database' => '/tmp/database.sqlite',
                    'driver' => 'sqlite',
                    'host' => 'localhost',
                ],
            ],
            'sqlite relative URL without host' => vec[
                'sqlite:///foo/database.sqlite',
                dict[
                    'database' => 'foo/database.sqlite',
                    'driver' => 'sqlite',
                ],
            ],
            'sqlite absolute URL without host' => vec[
                'sqlite:////tmp/database.sqlite',
                dict[
                    'database' => '/tmp/database.sqlite',
                    'driver' => 'sqlite',
                ],
            ],
            'sqlite memory' => vec[
                'sqlite:///:memory:',
                dict[
                    'database' => ':memory:',
                    'driver' => 'sqlite',
                ],
            ],
            'params parsed from URL override individual params' => vec[
                dict[
                    'url' => 'mysql://foo:bar@localhost/baz',
                    'password' => 'lulz',
                    'driver' => 'sqlite',
                ],
                dict[
                    'username' => 'foo',
                    'password' => 'bar',
                    'host' => 'localhost',
                    'database' => 'baz',
                    'driver' => 'mysql',
                ],
            ],
            'params not parsed from URL but individual params are preserved' =>
                vec[
                    dict[
                        'url' => 'mysql://foo:bar@localhost/baz',
                        'port' => 134,
                    ],
                    dict[
                        'username' => 'foo',
                        'password' => 'bar',
                        'host' => 'localhost',
                        'port' => 134,
                        'database' => 'baz',
                        'driver' => 'mysql',
                    ],
                ],
            'Microsoft SQL Server DSN strings are parsed for Microsoft SQL Server connections' =>
                vec[
                    dict[
                        'driver' => 'sqlsrv',
                        'host' => 'fallback-host',
                        'port' => 1433,
                        'database' => 'fallback-database',
                        'url' =>
                            'sqlsrv:Server=127.0.0.1,1444;Database=example_database;APP={Laravel;Worker}}};ApplicationIntent=ReadOnly;Authentication=SqlPassword;ColumnEncryption=Enabled;ConnectionPooling=0;Encrypt=true;KeyStoreAuthentication=KeyVaultClientSecret;KeyStorePrincipalId=example-client-id;KeyStoreSecret=example-secret;LoginTimeout=30;MultipleActiveResultSets=false;MultiSubnetFailover=1;TransactionIsolation=READ_COMMITTED;TrustServerCertificate=true',
                    ],
                    dict[
                        'driver' => 'sqlsrv',
                        'host' => '127.0.0.1',
                        'port' => 1444,
                        'database' => 'example_database',
                        'appname' => 'Laravel;Worker}',
                        'authentication' => 'SqlPassword',
                        'column_encryption' => 'Enabled',
                        'pooling' => false,
                        'encrypt' => 'true',
                        'key_store_authentication' => 'KeyVaultClientSecret',
                        'key_store_principal_id' => 'example-client-id',
                        'key_store_secret' => 'example-secret',
                        'login_timeout' => '30',
                        'multiple_active_result_sets' => false,
                        'multi_subnet_failover' => '1',
                        'transaction_isolation' => 'READ_COMMITTED',
                        'trust_server_certificate' => 'true',
                        'readonly' => true,
                    ],
                ],
            'Standalone Microsoft SQL Server DSN strings are parsed' => vec[
                'sqlsrv:Database=laravel;Encrypt=false;Server=localhost',
                dict[
                    'driver' => 'sqlsrv',
                    'database' => 'laravel',
                    'host' => 'localhost',
                    'encrypt' => 'false',
                ],
            ],
            'Microsoft SQL Server database URL using Laravel\'s database URL convention format' =>
                vec[
                    'sqlsrv://username:password@host:1433/database',
                    dict[
                        'driver' => 'sqlsrv',
                        'username' => 'username',
                        'password' => 'password',
                        'host' => 'host',
                        'port' => 1433,
                        'database' => 'database',
                    ],
                ],
            'query params from URL are used as extra params' => vec[
                'mysql://foo:bar@localhost/database?charset=UTF-8',
                dict[
                    'driver' => 'mysql',
                    'database' => 'database',
                    'host' => 'localhost',
                    'username' => 'foo',
                    'password' => 'bar',
                    'charset' => 'UTF-8',
                ],
            ],
            'simple URL with driver set apart' => vec[
                dict[
                    'url' => '//foo:bar@localhost/baz',
                    'driver' => 'sqlsrv',
                ],
                dict[
                    'username' => 'foo',
                    'password' => 'bar',
                    'host' => 'localhost',
                    'database' => 'baz',
                    'driver' => 'sqlsrv',
                ],
            ],
            'simple URL with percent encoding' => vec[
                'mysql://foo%3A:bar%2F@localhost/baz+baz%40',
                dict[
                    'username' => 'foo:',
                    'password' => 'bar/',
                    'host' => 'localhost',
                    'database' => 'baz+baz@',
                    'driver' => 'mysql',
                ],
            ],
            'simple URL with percent sign in password' => vec[
                'mysql://foo:bar%25bar@localhost/baz',
                dict[
                    'username' => 'foo',
                    'password' => 'bar%bar',
                    'host' => 'localhost',
                    'database' => 'baz',
                    'driver' => 'mysql',
                ],
            ],
            'simple URL with percent encoding in query' => vec[
                'mysql://foo:bar%25bar@localhost/baz?timezone=%2B00%3A00',
                dict[
                    'username' => 'foo',
                    'password' => 'bar%bar',
                    'host' => 'localhost',
                    'database' => 'baz',
                    'driver' => 'mysql',
                    'timezone' => '+00:00',
                ],
            ],
            'URL with mssql alias driver' => vec[
                'mssql://null',
                dict[
                    'driver' => 'sqlsrv',
                ],
            ],
            'URL with sqlsrv alias driver' => vec[
                'sqlsrv://null',
                dict[
                    'driver' => 'sqlsrv',
                ],
            ],
            'URL with mysql alias driver' => vec[
                'mysql://null',
                dict[
                    'driver' => 'mysql',
                ],
            ],
            'URL with mysql2 alias driver' => vec[
                'mysql2://null',
                dict[
                    'driver' => 'mysql',
                ],
            ],
            'URL with postgres alias driver' => vec[
                'postgres://null',
                dict[
                    'driver' => 'pgsql',
                ],
            ],
            'URL with postgresql alias driver' => vec[
                'postgresql://null',
                dict[
                    'driver' => 'pgsql',
                ],
            ],
            'URL with pgsql alias driver' => vec[
                'pgsql://null',
                dict[
                    'driver' => 'pgsql',
                ],
            ],
            'URL with sqlite alias driver' => vec[
                'sqlite://null',
                dict[
                    'driver' => 'sqlite',
                ],
            ],
            'URL with sqlite3 alias driver' => vec[
                'sqlite3://null',
                dict[
                    'driver' => 'sqlite',
                ],
            ],

            'URL with unknown driver' => vec[
                'foo://null',
                dict[
                    'driver' => 'foo',
                ],
            ],
            'Sqlite with foreign_key_constraints' => vec[
                'sqlite:////absolute/path/to/database.sqlite?foreign_key_constraints=true',
                dict[
                    'driver' => 'sqlite',
                    'database' => '/absolute/path/to/database.sqlite',
                    'foreign_key_constraints' => true,
                ],
            ],
            'Sqlite with busy_timeout' => vec[
                'sqlite:////absolute/path/to/database.sqlite?busy_timeout=5000',
                dict[
                    'driver' => 'sqlite',
                    'database' => '/absolute/path/to/database.sqlite',
                    'busy_timeout' => 5000,
                ],
            ],
            'Sqlite with journal_mode' => vec[
                'sqlite:////absolute/path/to/database.sqlite?journal_mode=WAL',
                dict[
                    'driver' => 'sqlite',
                    'database' => '/absolute/path/to/database.sqlite',
                    'journal_mode' => 'WAL',
                ],
            ],
            'Sqlite with synchronous' => vec[
                'sqlite:////absolute/path/to/database.sqlite?synchronous=NORMAL',
                dict[
                    'driver' => 'sqlite',
                    'database' => '/absolute/path/to/database.sqlite',
                    'synchronous' => 'NORMAL',
                ],
            ],

            'Most complex example with read and write subarrays all in string' =>
                vec[
                    'mysql://root:@null/database?read[host][]=192.168.1.1&write[host][]=196.168.1.2&sticky=true&charset=utf8mb4&collation=utf8mb4_unicode_ci&prefix=',
                    dict[
                        'read' => dict[
                            'host' => vec['192.168.1.1'],
                        ],
                        'write' => dict[
                            'host' => vec['196.168.1.2'],
                        ],
                        'sticky' => true,
                        'driver' => 'mysql',
                        'database' => 'database',
                        'username' => 'root',
                        'password' => '',
                        'charset' => 'utf8mb4',
                        'collation' => 'utf8mb4_unicode_ci',
                        'prefix' => '',
                    ],
                ],

            'Full example from doc that prove that there isn\'t any Breaking Change' =>
                vec[
                    dict[
                        'driver' => 'mysql',
                        'host' => '127.0.0.1',
                        'port' => '3306',
                        'database' => 'forge',
                        'username' => 'forge',
                        'password' => '',
                        'unix_socket' => '',
                        'charset' => 'utf8mb4',
                        'collation' => 'utf8mb4_unicode_ci',
                        'prefix' => '',
                        'prefix_indexes' => true,
                        'strict' => true,
                        'engine' => null,
                        'options' => dict['foo' => 'bar'],
                    ],
                    dict[
                        'driver' => 'mysql',
                        'host' => '127.0.0.1',
                        'port' => '3306',
                        'database' => 'forge',
                        'username' => 'forge',
                        'password' => '',
                        'unix_socket' => '',
                        'charset' => 'utf8mb4',
                        'collation' => 'utf8mb4_unicode_ci',
                        'prefix' => '',
                        'prefix_indexes' => true,
                        'strict' => true,
                        'engine' => null,
                        'options' => dict['foo' => 'bar'],
                    ],
                ],

            'Full example from doc with url overwriting parameters' => vec[
                dict[
                    'url' => 'mysql://root:pass@db/local',
                    'driver' => 'mysql',
                    'host' => '127.0.0.1',
                    'port' => '3306',
                    'database' => 'forge',
                    'username' => 'forge',
                    'password' => '',
                    'unix_socket' => '',
                    'charset' => 'utf8mb4',
                    'collation' => 'utf8mb4_unicode_ci',
                    'prefix' => '',
                    'prefix_indexes' => true,
                    'strict' => true,
                    'engine' => null,
                    'options' => dict['foo' => 'bar'],
                ],
                dict[
                    'driver' => 'mysql',
                    'host' => 'db',
                    'port' => '3306',
                    'database' => 'local',
                    'username' => 'root',
                    'password' => 'pass',
                    'unix_socket' => '',
                    'charset' => 'utf8mb4',
                    'collation' => 'utf8mb4_unicode_ci',
                    'prefix' => '',
                    'prefix_indexes' => true,
                    'strict' => true,
                    'engine' => null,
                    'options' => dict['foo' => 'bar'],
                ],
            ],
            'Redis Example' => vec[
                dict[
                    // Coming directly from Heroku documentation
                    'url' =>
                        'redis://h:asdfqwer1234asdf@ec2-111-1-1-1.compute-1.amazonaws.com:111',
                    'host' => '127.0.0.1',
                    'password' => null,
                    'port' => 6379,
                    'database' => 0,
                ],
                dict[
                    'driver' => 'tcp',
                    'host' => 'ec2-111-1-1-1.compute-1.amazonaws.com',
                    'port' => 111,
                    'database' => 0,
                    'username' => 'h',
                    'password' => 'asdfqwer1234asdf',
                ],
            ],
            'Redis example where URL ends with "/" and database is not present' =>
                vec[
                    dict[
                        'url' =>
                            'redis://h:asdfqwer1234asdf@ec2-111-1-1-1.compute-1.amazonaws.com:111/',
                        'host' => '127.0.0.1',
                        'password' => null,
                        'port' => 6379,
                        'database' => 2,
                    ],
                    dict[
                        'driver' => 'tcp',
                        'host' => 'ec2-111-1-1-1.compute-1.amazonaws.com',
                        'port' => 111,
                        'database' => 2,
                        'username' => 'h',
                        'password' => 'asdfqwer1234asdf',
                    ],
                ],
            'Redis Example with tls scheme' => vec[
                dict[
                    'url' =>
                        'tls://h:asdfqwer1234asdf@ec2-111-1-1-1.compute-1.amazonaws.com:111',
                    'host' => '127.0.0.1',
                    'password' => null,
                    'port' => 6379,
                    'database' => 0,
                ],
                dict[
                    'driver' => 'tls',
                    'host' => 'ec2-111-1-1-1.compute-1.amazonaws.com',
                    'port' => 111,
                    'database' => 0,
                    'username' => 'h',
                    'password' => 'asdfqwer1234asdf',
                ],
            ],
            'Redis Example with rediss scheme' => vec[
                dict[
                    'url' =>
                        'rediss://h:asdfqwer1234asdf@ec2-111-1-1-1.compute-1.amazonaws.com:111',
                    'host' => '127.0.0.1',
                    'password' => null,
                    'port' => 6379,
                    'database' => 0,
                ],
                dict[
                    'driver' => 'tls',
                    'host' => 'ec2-111-1-1-1.compute-1.amazonaws.com',
                    'port' => 111,
                    'database' => 0,
                    'username' => 'h',
                    'password' => 'asdfqwer1234asdf',
                ],
            ],
            'Valkey Example' => vec[
                dict[
                    // Coming directly from Heroku documentation
                    'url' =>
                        'valkey://h:asdfqwer1234asdf@ec2-111-1-1-1.compute-1.amazonaws.com:111',
                    'host' => '127.0.0.1',
                    'password' => null,
                    'port' => 6379,
                    'database' => 0,
                ],
                dict[
                    'driver' => 'tcp',
                    'host' => 'ec2-111-1-1-1.compute-1.amazonaws.com',
                    'port' => 111,
                    'database' => 0,
                    'username' => 'h',
                    'password' => 'asdfqwer1234asdf',
                ],
            ],
            'Valkey Example with valkeys scheme' => vec[
                dict[
                    'url' =>
                        'valkeys://h:asdfqwer1234asdf@ec2-111-1-1-1.compute-1.amazonaws.com:111',
                    'host' => '127.0.0.1',
                    'password' => null,
                    'port' => 6379,
                    'database' => 0,
                ],
                dict[
                    'driver' => 'tls',
                    'host' => 'ec2-111-1-1-1.compute-1.amazonaws.com',
                    'port' => 111,
                    'database' => 0,
                    'username' => 'h',
                    'password' => 'asdfqwer1234asdf',
                ],
            ],
        ];
    }
}

<<__EntryPoint>>
async function laravel_support_configuration_url_parser_test(
): Awaitable<void> {
    await (new ConfigurationUrlParserTest())->run();
}
