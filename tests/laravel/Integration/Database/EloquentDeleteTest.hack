namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\{Str, Vec};
use type Hacklar\Comparison;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentDeleteTest.php.
 *
 * The posts, comments, roles and my_posts tables become the fixtures
 * DbtPost, DbtComment, DbtRole and DbtMyPost over an in-memory SQLite
 * database, the default connection of Model's resolver. The observer
 * object becomes a map from event name to callback, and the $_SERVER
 * flags become references.
 *
 * Hack-forced differences:
 * - testDestroy: model queries select the schema's columns by name, so the
 *   logged select is checked for its table and key list, not "select *".
 *
 * Left out:
 * - testDeleteWithLimitAndJoinThrowsExceptionOnMySql: MySQL only, and this
 *   file runs on SQLite.
 * - testDestroy's unguard()/reguard(): the fixture creates with an empty
 *   shape, which needs no mass assignment.
 */
final class EloquentDeleteTest extends TestCase {
    public async function testDeleteUseLimitWithoutJoins(): Awaitable<void> {
        $db = await integration_database();
        for ($i = 0; $i < 10; $i++) {
            await Models\DbtPost::query($db)->create(shape());
        }

        await Models\DbtPost::query($db)->latest(#id)->limit(1)->delete();

        self::assertSame(9, await Models\DbtPost::query($db)->count());
    }

    public async function testDeleteUseLimitWithJoins(): Awaitable<void> {
        $db = await integration_database();
        for ($i = 0; $i < 10; $i++) {
            $post = await Models\DbtPost::query($db)->create(shape());
            await Models\DbtComment::query($db)->create(
                shape('post_id' => $post->id),
            );
        }

        await Models\DbtPost::query($db)
            ->join(
                Models\DbtComment::query($db),
                $join ==> $join->on(#id, #post_id),
            )
            ->where(#id, 8, Comparison::GT)
            ->orderBy(#id)
            ->limit(1)
            ->delete();

        self::assertSame(9, await Models\DbtPost::query($db)->count());
    }

    public async function testForceDeletedEventIsFired(): Awaitable<void> {
        $db = await integration_database();
        $observed = new \HH\Lib\Ref(null);
        $role = await Models\DbtRole::create($db, shape());
        Models\DbtRole::observe(dict[
            'forceDeleted' => $model ==> {
                $observed->value = $model;
                return null;
            },
        ]);
        try {
            await $role->delete();
            self::assertNull($observed->value);

            await $role->forceDelete();

            self::assertSame($role->id, $observed->value?->id);
        } finally {
            Models\DbtRole::flushEventListeners();
        }
    }

    public async function testForceDeletingEventIsFired(): Awaitable<void> {
        $db = await integration_database();
        $observed = new \HH\Lib\Ref(null);
        $role = await Models\DbtRole::create($db, shape());
        Models\DbtRole::observe(dict[
            'forceDeleted' => $model ==> {
                $observed->value = $model;
                return null;
            },
        ]);
        try {
            await $role->forceDelete();

            self::assertSame($role->id, $observed->value?->id);
        } finally {
            Models\DbtRole::flushEventListeners();
        }
    }

    public async function testDeleteQuietly(): Awaitable<void> {
        $db = await integration_database();
        $flag = new \HH\Lib\Ref('\(^_^)/');
        $clear = $_model ==> {
            $flag->value = null;
            return null;
        };
        Models\DbtPost::deleting($clear);
        Models\DbtPost::deleted($clear);
        Models\DbtRole::deleting($clear);
        Models\DbtRole::deleted($clear);
        Models\DbtRole::softDeleted($clear);
        try {
            $post = await Models\DbtPost::query($db)->create(shape());
            $result = await $post->deleteQuietly();

            self::assertSame('\(^_^)/', $flag->value);
            self::assertTrue($result);
            self::assertFalse($post->exists);

            $role = await Models\DbtRole::create($db, shape());
            $result = await $role->deleteQuietly();
            self::assertTrue($result);
            self::assertSame('\(^_^)/', $flag->value);
        } finally {
            Models\DbtPost::flushEventListeners();
            Models\DbtRole::flushEventListeners();
        }
    }

    public async function testDestroy(): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtMyPost::query($db)->create(shape());
        await Models\DbtMyPost::query($db)->create(shape());

        $db->enableQueryLog();
        $events = new \HH\Lib\Ref(dict[]);
        $record = (string $event) ==> $model ==> {
            $events->value[$event] ??= vec[];
            $events->value[$event][] = $model->my_id;
            return null;
        };
        Models\DbtMyPost::retrieved($record('retrieved'));
        Models\DbtMyPost::deleting($record('deleting'));
        Models\DbtMyPost::deleted($record('deleted'));
        try {
            await Models\DbtMyPost::destroy(1, 2, 3, 4);

            self::assertSame(vec[1, 2], $events->value['retrieved'] ?? null);
            self::assertSame(vec[1, 2], $events->value['deleting'] ?? null);
            self::assertSame(vec[1, 2], $events->value['deleted'] ?? null);

            $logs = Vec\map(
                $db->getQueryLog(),
                $log ==> shape(
                    'query' => Str\replace_every(
                        $log['query'],
                        dict['`' => '"', '[' => '"', ']' => '"'],
                    ),
                    'bindings' => $log['bindings'],
                ),
            );

            self::assertSame(0, await Models\DbtMyPost::query($db)->count());

            self::assertStringStartsWith(
                'select ',
                Str\lowercase($logs[0]['query']),
            );
            self::assertStringContainsString(
                ' from "dbt_my_posts" where "my_id" in (',
                Str\lowercase($logs[0]['query']),
            );
            self::assertStringStartsWith(
                'delete from "dbt_my_posts" where "my_id" = ',
                Str\lowercase($logs[1]['query']),
            );
            self::assertEquals(vec[1], $logs[1]['bindings']);
            self::assertStringStartsWith(
                'delete from "dbt_my_posts" where "my_id" = ',
                Str\lowercase($logs[2]['query']),
            );
            self::assertEquals(vec[2], $logs[2]['bindings']);
            self::assertCount(3, $logs);
        } finally {
            Models\DbtMyPost::flushEventListeners();
        }
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_delete_test(): Awaitable<void> {
    await (new EloquentDeleteTest())->run();
}
