namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Collection;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentCollectionQueueableTest.php.
 *
 * The test doubles become subclasses of generated fixtures (the
 * dbt_aq_users_posts pivot and DbtNsUser) that count getQueueableId()
 * calls; the JSON case's model throws from getKey().
 */
final class DatabaseEloquentCollectionQueueableTest extends TestCase {
    public async function testSerializesPivotsEntitiesId(): Awaitable<void> {
        $spy = new QueueablePivotSpy(await SQLiteConnector::open(':memory:'));
        $c = new Collection(vec[$spy]);

        $c->getQueueableIds();

        self::assertSame(1, $spy->queueableIdCalls);
    }

    public async function testSerializesModelEntitiesById(): Awaitable<void> {
        $spy = new QueueableModelSpy(await SQLiteConnector::open(':memory:'));
        $c = new Collection(vec[$spy]);

        $c->getQueueableIds();

        self::assertSame(1, $spy->queueableIdCalls);
    }

    public async function testJsonSerializationOfCollectionQueueableIdsWorks(
    ): Awaitable<void> {
        // When the ID of a Model is binary instead of int or string, the
        // Collection serialization + JSON encoding breaks because of UTF-8
        // issues. Encoding of a QueueableCollection must favor
        // QueueableEntity::getQueueableId().
        $mock = new QueueableModelSpy(await SQLiteConnector::open(':memory:'));
        $c = new Collection(vec[$mock]);

        $payload = dict['ids' => $c->getQueueableIds()];

        self::assertSame(
            '{"ids":["mocked"]}',
            \json_encode($payload),
            'EloquentCollection is not using the QueueableEntity::getQueueableId() method.',
        );
    }
}

final class QueueableModelSpy extends Models\DbtNsUser {
    public int $queueableIdCalls = 0;

    <<__Override>>
    public function getKey(): ?int {
        throw new \LogicException('getKey() should not be called');
    }

    <<__Override>>
    public function getQueueableId(): mixed {
        $this->queueableIdCalls++;
        return 'mocked';
    }
}

final class QueueablePivotSpy extends Models\DbtAqUserPost {
    public int $queueableIdCalls = 0;

    <<__Override>>
    public function getQueueableId(): mixed {
        $this->queueableIdCalls++;
        return 'pivot';
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_collection_queueable_test(
): Awaitable<void> {
    await (new DatabaseEloquentCollectionQueueableTest())->run();
}
