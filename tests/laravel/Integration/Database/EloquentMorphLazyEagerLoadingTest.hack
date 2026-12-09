namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Collection;

/**
 * Port of laravel/framework
 * tests/Integration/Database/EloquentMorphLazyEagerLoadingTest.php.
 *
 * Hack-forced differences:
 * - The comment and post are the generated Notes, whose subject morphs to
 *   Posts ('post') and Users ('member'), and Posts, whose author is a
 *   Users, over an in-memory SQLite database.
 * - loadMorph() takes the morph-to label, a target that picks one morph
 *   type's model from the relation value, and that type's relation labels;
 *   Laravel maps each morph class or alias to relation names in one call.
 *   The morph map is the generated aliases, so the two Laravel cases (by
 *   class and by alias) are one case each for a model and a collection.
 * - testLoadMorphCount is an addition covering the Model and Collection
 *   loadMorphCount(), which take the target the same way.
 */
final class EloquentMorphLazyEagerLoadingTest extends TestCase {
    public async function testLazyEagerLoading(): Awaitable<void> {
        $db = await self::database();
        $comment = await Models\Notes::query($db)->firstOrFail();

        await $comment->loadMorph(
            Models\NotesRelations::subject,
            self::post<>,
            Models\PostsRelations::author,
        );

        self::assertTrue(
            $comment->relationLoaded(Models\NotesRelations::subject),
        );
        $post =
            self::post($comment->getRelation(Models\NotesRelations::subject));
        self::assertTrue(
            $post?->relationLoaded(Models\PostsRelations::author) ?? false,
        );
    }

    public async function testLazyEagerLoadingOnACollection(): Awaitable<void> {
        $db = await self::database();
        $models = await Models\Notes::query($db)->get();
        $comments = new Collection($models);

        await $comments->loadMorph(
            Models\NotesRelations::subject,
            self::post<>,
            Models\PostsRelations::author,
        );

        $post =
            self::post($models[0]->getRelation(Models\NotesRelations::subject));
        self::assertSame(
            1,
            $post?->getRelation(Models\PostsRelations::author)?->id,
        );
        // The member target is not a post, so nothing loads on it.
        self::assertNull(
            self::post($models[1]->getRelation(Models\NotesRelations::subject)),
        );
    }

    public async function testLoadMorphCount(): Awaitable<void> {
        $db = await self::database();
        $comment = await Models\Notes::query($db)->firstOrFail();
        await $comment->loadMorphCount(
            Models\NotesRelations::subject,
            self::post<>,
            Models\PostsRelations::notes,
        );
        $post =
            self::post($comment->getRelation(Models\NotesRelations::subject));
        self::assertSame(
            1,
            $post?->getAggregate(Models\PostsRelations::notes->count()),
        );

        $models = await Models\Notes::query($db)->get();
        $comments = new Collection($models);
        await $comments->loadMorphCount(
            Models\NotesRelations::subject,
            self::post<>,
            Models\PostsRelations::notes,
        );
        self::assertSame(
            1,
            self::post($models[0]->getRelation(Models\NotesRelations::subject))
                ?->getAggregate(Models\PostsRelations::notes->count()),
        );
    }

    public static function post(?Models\NotesSubject $subject): ?Models\Posts {
        return $subject is Models\NotesSubjectPost ? $subject->model : null;
    }

    public static async function database(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL, bio TEXT, score INTEGER NOT NULL DEFAULT 0)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE posts (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL, rating DOUBLE, metadata TEXT)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE notes (id BIGINT PRIMARY KEY, body TEXT NOT NULL, subject_type VARCHAR(40), subject_id BIGINT)',
        ));
        await Models\Users::create(
            shape(
                'id' => 1,
                'name' => 'Ada',
                'email' => 'ada@example.test',
            ),
            $db,
        );
        await Models\Posts::create(
            shape(
                'id' => 1,
                'user_id' => 1,
                'title' => 'First',
            ),
            $db,
        );
        foreach (
            vec[tuple(1, 'post'), tuple(2, 'member')] as list($id, $type)
        ) {
            $note = new Models\Notes($db, shape('id' => $id, 'body' => 'Note'));
            $note->subject_type = $type;
            $note->subject_id = 1;
            await $note->save();
        }
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_morph_lazy_eager_loading_test(
): Awaitable<void> {
    await (new EloquentMorphLazyEagerLoadingTest())->run();
}
