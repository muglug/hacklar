namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use function Hacklar\Test\Laravel\Integration\Database\integration_database;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentMorphTest.php.
 *
 * The relations are the fixture DbtMoPost's attachmentRelation() (morphOne
 * of DbtMoAttachment) and commentsRelation() (morphMany of DbtMoComment)
 * over an in-memory SQLite database instead of stub models; the morph
 * type is the alias 'post' rather than the class name.
 *
 * Hack-forced differences:
 * - The typed builder selects the table's columns by name and quotes
 *   identifiers with backticks, so the SQL assertions check the WHERE
 *   tail. The generated morphOne is ordered by id, as its lazy load picks
 *   the first row.
 * - Generated keys have a fixed type, so the string-keyed parent of
 *   testMorphOneEagerConstraintsAreProperlyAdded is an integer-keyed one.
 * - The eager IN list binds its keys, where Laravel inlines integer keys,
 *   and the morph type column is unqualified.
 */
final class DatabaseEloquentMorphTest extends TestCase {
    public async function testMorphOneSetsProperConstraints(): Awaitable<void> {
        $db = await integration_database();
        $relation = self::post($db, 1)->attachmentRelation();

        self::assertStringEndsWith(
            ' FROM `dbt_mo_attachments` WHERE `attachable_type` = ? AND `dbt_mo_attachments`.`attachable_id` = ? AND `dbt_mo_attachments`.`attachable_id` IS NOT NULL ORDER BY `id` ASC',
            $relation->getQuery()->toSql()->text(),
        );
        self::assertSame(vec['post', 1], $relation->getQuery()->getBindings());
    }

    public async function testMorphOneEagerConstraintsAreProperlyAdded(
    ): Awaitable<void> {
        $db = await integration_database();
        $relation = self::post($db, 1)->attachmentRelation();

        $relation->addEagerConstraints(
            vec[self::post($db, 1), self::post($db, 2)],
        );

        self::assertStringEndsWith(
            ' FROM `dbt_mo_attachments` WHERE `attachable_type` = ? AND `dbt_mo_attachments`.`attachable_id` = ? AND `dbt_mo_attachments`.`attachable_id` IS NOT NULL AND `dbt_mo_attachments`.`attachable_id` IN (?, ?) AND `attachable_type` = ? ORDER BY `id` ASC',
            $relation->getQuery()->toSql()->text(),
        );
        self::assertSame(
            vec['post', 1, 1, 2, 'post'],
            $relation->getQuery()->getBindings(),
        );
    }

    public async function testMorphManySetsProperConstraints(
    ): Awaitable<void> {
        $db = await integration_database();
        $relation = self::post($db, 1)->commentsRelation();

        self::assertStringEndsWith(
            ' FROM `dbt_mo_comments` WHERE `commentable_type` = ? AND `dbt_mo_comments`.`commentable_id` = ? AND `dbt_mo_comments`.`commentable_id` IS NOT NULL',
            $relation->getQuery()->toSql()->text(),
        );
        self::assertSame(vec['post', 1], $relation->getQuery()->getBindings());
    }

    public async function testMorphManyEagerConstraintsAreProperlyAdded(
    ): Awaitable<void> {
        $db = await integration_database();
        $relation = self::post($db, 1)->commentsRelation();

        $relation->addEagerConstraints(
            vec[self::post($db, 1), self::post($db, 2)],
        );

        self::assertStringEndsWith(
            ' FROM `dbt_mo_comments` WHERE `commentable_type` = ? AND `dbt_mo_comments`.`commentable_id` = ? AND `dbt_mo_comments`.`commentable_id` IS NOT NULL AND `dbt_mo_comments`.`commentable_id` IN (?, ?) AND `commentable_type` = ?',
            $relation->getQuery()->toSql()->text(),
        );
        self::assertSame(
            vec['post', 1, 1, 2, 'post'],
            $relation->getQuery()->getBindings(),
        );
    }

    private static function post(
        \Illuminate\Database\Connection $db,
        int $id,
    ): Models\DbtMoPost {
        $post = new Models\DbtMoPost($db);
        $post->id = $id;
        return $post;
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_morph_test(): Awaitable<void> {
    await (new DatabaseEloquentMorphTest())->run();
}
