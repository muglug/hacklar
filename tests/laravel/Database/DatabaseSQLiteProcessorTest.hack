namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Query\Processors\SQLiteProcessor;

/**
 * Port of laravel/framework tests/Database/DatabaseSQLiteProcessorTest.php.
 *
 * Rows are dicts; the second pass over PDO::FETCH_CLASS objects is left
 * out, since rows are never objects here.
 */
final class DatabaseSQLiteProcessorTest extends TestCase {
    public function testProcessColumns(): void {
        $processor = new SQLiteProcessor();
        $listing = vec[
            dict[
                'name' => 'id',
                'type' => 'INTEGER',
                'nullable' => '0',
                'default' => '',
                'primary' => '1',
                'extra' => 1,
            ],
            dict[
                'name' => 'name',
                'type' => 'varchar',
                'nullable' => '1',
                'default' => 'foo',
                'primary' => '0',
                'extra' => 1,
            ],
            dict[
                'name' => 'is_active',
                'type' => 'tinyint(1)',
                'nullable' => '0',
                'default' => '1',
                'primary' => '0',
                'extra' => 1,
            ],
            dict[
                'name' => 'with/slash',
                'type' => 'tinyint(1)',
                'nullable' => '0',
                'default' => '1',
                'primary' => '0',
                'extra' => 1,
            ],
        ];
        $expected = vec[
            dict[
                'name' => 'id',
                'type_name' => 'integer',
                'type' => 'integer',
                'collation' => null,
                'nullable' => false,
                'default' => '',
                'auto_increment' => true,
                'comment' => null,
                'generation' => null,
            ],
            dict[
                'name' => 'name',
                'type_name' => 'varchar',
                'type' => 'varchar',
                'collation' => null,
                'nullable' => true,
                'default' => 'foo',
                'auto_increment' => false,
                'comment' => null,
                'generation' => null,
            ],
            dict[
                'name' => 'is_active',
                'type_name' => 'tinyint',
                'type' => 'tinyint(1)',
                'collation' => null,
                'nullable' => false,
                'default' => '1',
                'auto_increment' => false,
                'comment' => null,
                'generation' => null,
            ],
            dict[
                'name' => 'with/slash',
                'type_name' => 'tinyint',
                'type' => 'tinyint(1)',
                'collation' => null,
                'nullable' => false,
                'default' => '1',
                'auto_increment' => false,
                'comment' => null,
                'generation' => null,
            ],
        ];
        self::assertEquals($expected, $processor->processColumns($listing));
    }
}

<<__EntryPoint>>
async function database_sqlite_processor_test(): Awaitable<void> {
    await (new DatabaseSQLiteProcessorTest())->run();
}
