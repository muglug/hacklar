namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use function Hacklar\Test\Laravel\Integration\Database\integration_database;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentComparesRelatedModelsTest.php.
 *
 * Laravel's data providers run each scenario over a HasOne, MorphOne,
 * BelongsTo and MorphTo of one stub model. Here each relation is a
 * fixture relation over an in-memory SQLite database:
 * - HasOne: RelUser::contract() compared with RelContract models.
 * - BelongsTo: RelContract::user() compared with RelUser models.
 * - MorphOne: DbtMoPost::attachmentRelation() compared with
 *   DbtMoAttachment models.
 * - MorphTo: DbtMoAttachment::attachableRelation() compared with posts.
 *
 * Hack-forced differences:
 * - Generated keys are typed int, so the string-key scenarios ('same
 *   keys' with 'abc', 'integer parent key' and 'integer related key'
 *   mixing '1' and 1, and 'both keys empty strings') are left out; a
 *   zero key stands in for the empty one, as both are empty() in PHP.
 * - A null key is an unsaved model with no key, where the column type
 *   allows it.
 * - The 'different connection' related model is a subclass that names
 *   another connection.
 *
 * Left out:
 * - The 'different table' scenarios: a generated model's table is its
 *   class constant, so a related model cannot name another table.
 */
final class DatabaseEloquentComparesRelatedModelsTest extends TestCase {
    public async function testIsNotNull(): Awaitable<void> {
        $db = await integration_database();
        self::assertFalse(self::user($db, 1)->contract()->is(null));
        self::assertTrue(self::user($db, 1)->contract()->isNot(null));
        self::assertFalse(self::contract($db, 1)->user()->is(null));
        self::assertTrue(self::contract($db, 1)->user()->isNot(null));
        self::assertFalse(self::post($db, 1)->attachmentRelation()->is(null));
        self::assertTrue(self::post($db, 1)->attachmentRelation()->isNot(null));
        self::assertFalse(
            self::attachment($db, 1)->attachableRelation()->is(null),
        );
        self::assertTrue(
            self::attachment($db, 1)->attachableRelation()->isNot(null),
        );
    }

    public async function testHasOneComparesKeysAndConnection(
    ): Awaitable<void> {
        $db = await integration_database();
        $relation = (int $key) ==> self::user($db, $key)->contract();

        self::assertComparison(
            true,
            $relation(1),
            self::contract($db, 1),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            (new Models\RelUser($db))->contract(),
            self::contract($db, 1),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(0),
            self::contract($db, 0),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(1),
            self::contract($db, 2),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(1),
            self::contract($db, 1, 'other_connection'),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
    }

    public async function testBelongsToComparesKeysAndConnection(
    ): Awaitable<void> {
        $db = await integration_database();
        $relation = (int $key) ==> self::contract($db, $key)->user();

        self::assertComparison(
            true,
            $relation(1),
            self::user($db, 1),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(1),
            new Models\RelUser($db),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(0),
            self::user($db, 0),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(1),
            self::user($db, 2),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(1),
            self::user($db, 1, 'other_connection'),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
    }

    public async function testMorphOneComparesKeysAndConnection(
    ): Awaitable<void> {
        $db = await integration_database();
        $relation = (int $key) ==> self::post($db, $key)->attachmentRelation();

        self::assertComparison(
            true,
            $relation(1),
            self::attachment($db, 1),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            (new Models\DbtMoPost($db))->attachmentRelation(),
            self::attachment($db, 1),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(1),
            new Models\DbtMoAttachment($db),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(0),
            self::attachment($db, 0),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(1),
            self::attachment($db, 2),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(1),
            self::attachment($db, 1, 'other_connection'),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
    }

    public async function testMorphToComparesKeysAndConnection(
    ): Awaitable<void> {
        $db = await integration_database();
        $relation = (?int $key) ==> self::attachment($db, $key)
            ->attachableRelation();
        $target = (int $key, ?string $connection = null) ==>
            new Models\DbtMoAttachmentAttachablePost(
                self::post($db, $key, $connection),
            );

        self::assertComparison(
            true,
            $relation(1),
            $target(1),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(null),
            $target(1),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(1),
            new Models\DbtMoAttachmentAttachablePost(new Models\DbtMoPost($db)),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(0),
            $target(0),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(1),
            $target(2),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
        self::assertComparison(
            false,
            $relation(1),
            $target(1, 'other_connection'),
            ($r, $m) ==> tuple($r->is($m), $r->isNot($m)),
        );
    }

    private static function assertComparison<TRelation, TModel>(
        bool $expected,
        TRelation $relation,
        TModel $model,
        (function(TRelation, TModel): (bool, bool)) $compare,
    ): void {
        list($is, $isNot) = $compare($relation, $model);
        self::assertSame($expected, $is);
        self::assertSame(!$expected, $isNot);
    }

    private static function user(
        Connection $db,
        int $id,
        ?string $connection = null,
    ): Models\RelUser {
        $user = new CmpUser($db);
        $user->id = $id;
        return $connection is null ? $user : $user->named($connection);
    }

    private static function contract(
        Connection $db,
        int $key,
        ?string $connection = null,
    ): Models\RelContract {
        $contract = new CmpContract(
            $db,
            shape('id' => 9, 'user_id' => $key, 'title' => 'Contract'),
        );
        return $connection is null ? $contract : $contract->named($connection);
    }

    private static function post(
        Connection $db,
        int $id,
        ?string $connection = null,
    ): Models\DbtMoPost {
        $post = new CmpPost($db);
        $post->id = $id;
        return $connection is null ? $post : $post->named($connection);
    }

    private static function attachment(
        Connection $db,
        ?int $key,
        ?string $connection = null,
    ): Models\DbtMoAttachment {
        $attachment = new CmpAttachment($db);
        $attachment->attachable_type = 'post';
        $attachment->attachable_id = $key;
        return
            $connection is null ? $attachment : $attachment->named($connection);
    }
}

final class CmpUser extends Models\RelUser {
    public function named(string $connection): this {
        $this->connectionName = $connection;
        return $this;
    }
}

final class CmpContract extends Models\RelContract {
    public function named(string $connection): this {
        $this->connectionName = $connection;
        return $this;
    }
}

final class CmpPost extends Models\DbtMoPost {
    public function named(string $connection): this {
        $this->connectionName = $connection;
        return $this;
    }
}

final class CmpAttachment extends Models\DbtMoAttachment {
    public function named(string $connection): this {
        $this->connectionName = $connection;
        return $this;
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_compares_related_models_test(
): Awaitable<void> {
    await (new DatabaseEloquentComparesRelatedModelsTest())->run();
}
