namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelWithoutEventsTest.php.
 *
 * AutoFilledModel becomes the fixture DbtAutoFilledModel over an in-memory
 * SQLite database; its boot() saving listener is registered by the test.
 */
final class EloquentModelWithoutEventsTest extends TestCase {
    public async function testWithoutEventsRegistersBootedListenersForLater(
    ): Awaitable<void> {
        $db = await integration_database();
        Models\DbtAutoFilledModel::saving($model ==> {
            $model->project = 'Laravel';
            return null;
        });
        try {
            $model = await Models\DbtAutoFilledModel::withoutEvents(
                () ==> Models\DbtAutoFilledModel::create(shape(), $db),
            );

            self::assertNull($model->project);

            await $model->save();

            self::assertSame('Laravel', $model->project);
        } finally {
            Models\DbtAutoFilledModel::flushEventListeners();
        }
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_model_without_events_test(
): Awaitable<void> {
    await (new EloquentModelWithoutEventsTest())->run();
}
