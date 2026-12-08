namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Query\Processors\MariaDbProcessor;

/**
 * Port of laravel/framework tests/Database/DatabaseMariaDbProcessorTest.php.
 *
 * Rows are dicts; the second pass over PDO::FETCH_CLASS objects is left
 * out, since rows are never objects here.
 */
final class DatabaseMariaDbProcessorTest extends TestCase {
    public function testProcessColumns(): void {
        $processor = new MariaDbProcessor();
        $listing = vec[
            dict[
                'name' => 'id',
                'type_name' => 'bigint',
                'type' => 'bigint',
                'collation' => 'collate',
                'nullable' => 'YES',
                'default' => '',
                'extra' => 'auto_increment',
                'comment' => 'bar',
                'expression' => null,
            ],
            dict[
                'name' => 'name',
                'type_name' => 'varchar',
                'type' => 'varchar(100)',
                'collation' => 'collate',
                'nullable' => 'NO',
                'default' => 'foo',
                'extra' => '',
                'comment' => '',
                'expression' => null,
            ],
            dict[
                'name' => 'email',
                'type_name' => 'varchar',
                'type' => 'varchar(100)',
                'collation' => 'collate',
                'nullable' => 'YES',
                'default' => 'NULL',
                'extra' => 'on update CURRENT_TIMESTAMP',
                'comment' => 'NULL',
                'expression' => null,
            ],
        ];
        $expected = vec[
            dict[
                'name' => 'id',
                'type_name' => 'bigint',
                'type' => 'bigint',
                'collation' => 'collate',
                'nullable' => true,
                'default' => '',
                'auto_increment' => true,
                'comment' => 'bar',
                'generation' => null,
            ],
            dict[
                'name' => 'name',
                'type_name' => 'varchar',
                'type' => 'varchar(100)',
                'collation' => 'collate',
                'nullable' => false,
                'default' => 'foo',
                'auto_increment' => false,
                'comment' => null,
                'generation' => null,
            ],
            dict[
                'name' => 'email',
                'type_name' => 'varchar',
                'type' => 'varchar(100)',
                'collation' => 'collate',
                'nullable' => true,
                'default' => 'NULL',
                'auto_increment' => false,
                'comment' => 'NULL',
                'generation' => null,
            ],
        ];
        self::assertEquals($expected, $processor->processColumns($listing));
    }
}

<<__EntryPoint>>
async function laravel_database_mariadb_processor_test(): Awaitable<void> {
    await (new DatabaseMariaDbProcessorTest())->run();
}
