namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentMorphToTest.php.
 *
 * The relation is the generated Notes::subjectRelation(), which morphs to
 * Posts ('post') and Users ('member'), over an in-memory SQLite database
 * instead of mocked builders. Hack-forced differences:
 *
 * - Targets are the generated NotesSubject union, so associate() takes a
 *   NotesSubjectPost or NotesSubjectMember and null goes through
 *   dissociate().
 * - The relation's own query is the declaring model's query limited to no
 *   rows; getEager() loads each type through the generated lookups and
 *   sets the relation, as Laravel's matchToMorphParents does.
 * - createModelByType() knows only the configured aliases, so an unknown
 *   type fails the generated invariant instead of the morph map check.
 *
 * Left out: the enum and stringable dictionary keys (morph columns are
 * typed scalars here), withDefault() (a default needs a known target type),
 * and the zero and empty-string morph type cases, which test Laravel's
 * choice between morphEagerTo and morphInstanceTo.
 */
final class DatabaseEloquentMorphToTest extends TestCase {
    public async function testLookupDictionaryIsProperlyConstructed(
    ): Awaitable<void> {
        $db = await self::database();
        $one = self::note($db, 1, 'post', 1);
        $two = self::note($db, 2, 'post', 1);
        $three = self::note($db, 3, 'member', 2);
        $blank = self::note($db, 4, null, null);
        $relation = $one->subjectRelation();
        $relation->addEagerConstraints(vec[$one, $two, $three, $blank]);

        $dictionary = $relation->getDictionary();
        self::assertSame(vec['post', 'member'], \HH\Lib\Vec\keys($dictionary));
        self::assertSame(vec[$one, $two], $dictionary['post'][1] ?? null);
        self::assertSame(vec[$three], $dictionary['member'][2] ?? null);
    }

    public async function testEagerResultsAreMatchedToTheirParents(
    ): Awaitable<void> {
        $db = await self::database();
        $one = self::note($db, 1, 'post', 1);
        $two = self::note($db, 2, 'member', 1);
        $missing = self::note($db, 3, 'post', 99);
        $relation = $one->subjectRelation();
        $relation->addEagerConstraints(vec[$one, $two, $missing]);
        $models = $relation->initRelation(vec[$one, $two, $missing], 'subject');
        self::assertSame($models, $relation->match($models, vec[], 'subject'));
        self::assertNull($missing->getRelation(Models\NotesRelations::subject));

        $loaded = await $relation->getEager();

        self::assertSame(vec[$one, $two, $missing], $loaded);
        $post = $one->getRelation(Models\NotesRelations::subject);
        $member = $two->getRelation(Models\NotesRelations::subject);
        self::assertTrue($post is Models\NotesSubjectPost);
        self::assertTrue($member is Models\NotesSubjectMember);
        self::assertNull($missing->getRelation(Models\NotesRelations::subject));
    }

    public async function testPerTypeCallbacksApplyToEagerResults(
    ): Awaitable<void> {
        $db = await self::database();
        $one = self::note($db, 1, 'post', 1);
        $two = self::note($db, 2, 'member', 1);
        $relation = $one->subjectRelation()
            ->withTrashed()
            ->withoutTrashed()
            ->onlyTrashed()
            ->withTrashed()
            ->morphWithCount(shape())
            ->morphWith(shape(
                'post' => (Models\PostsQuery $query) ==>
                    $query->with(Models\PostsRelations::author),
            ))
            ->constrain(shape(
                'member' => (Models\UsersQuery $query) ==>
                    $query->where(#name, 'Nobody'),
            ));
        $relation->addEagerConstraints(vec[$one, $two]);
        await $relation->getEager();

        $post = $one->getRelation(Models\NotesRelations::subject);
        self::assertTrue($post is Models\NotesSubjectPost);
        invariant($post is Models\NotesSubjectPost, 'post target');
        self::assertTrue(
            $post->model->relationLoaded(Models\PostsRelations::author),
        );
        self::assertNull($two->getRelation(Models\NotesRelations::subject));
    }

    public async function testAssociateMethodSetsForeignKeyAndTypeOnModel(
    ): Awaitable<void> {
        $db = await self::database();
        $note = self::note($db, 1, null, null);
        $relation = $note->subjectRelation();
        $user = await Models\Users::findOrFail(1, $db);
        $target = new Models\NotesSubjectMember($user);

        $parent = $relation->associate($target);

        self::assertSame($note, $parent);
        self::assertSame(1, $parent->subject_id);
        self::assertSame('member', $parent->subject_type);
        self::assertSame(
            $target,
            $parent->getRelation(Models\NotesRelations::subject),
        );
        self::assertTrue($relation->is($target));
        self::assertTrue(
            $relation->isNot(
                new Models\NotesSubjectPost(
                    await Models\Posts::findOrFail(1, $db),
                ),
            ),
        );
        self::assertTrue($relation->isNot(null));
    }

    public async function testDissociateMethodDeletesUnsetsKeyAndTypeOnModel(
    ): Awaitable<void> {
        $db = await self::database();
        $note = self::note($db, 1, 'post', 1);
        $relation = $note->subjectRelation();

        $parent = $relation->dissociate();

        self::assertNull($parent->subject_id);
        self::assertNull($parent->subject_type);
        self::assertTrue(
            $parent->relationLoaded(Models\NotesRelations::subject),
        );
        self::assertNull($parent->getRelation(Models\NotesRelations::subject));
    }

    public async function testCreateModelByType(): Awaitable<void> {
        $db = await self::database();
        $relation = self::note($db, 1, 'post', 1)->subjectRelation();

        self::assertTrue($relation->createModelByType('post') is Models\Posts);
        self::assertTrue(
            $relation->createModelByType('member') is Models\Users,
        );
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $relation->createModelByType('poisoned'),
        );
    }

    public async function testKeyNames(): Awaitable<void> {
        $db = await self::database();
        $relation = self::note($db, 1, 'post', 1)->subjectRelation();

        self::assertSame('subject_type', $relation->getMorphType());
        self::assertSame('subject_id', $relation->getForeignKeyName());
        self::assertSame(
            'notes.subject_id',
            $relation->getQualifiedForeignKeyName(),
        );
        self::assertSame('id', $relation->getOwnerKeyName());
        self::assertSame('posts.id', $relation->getQualifiedOwnerKeyName());
        self::assertSame(
            '',
            self::note($db, 2, null, null)->subjectRelation()
                ->getQualifiedOwnerKeyName(),
        );
    }

    public async function testForwardedQueriesNeverReachOtherChildren(
    ): Awaitable<void> {
        $db = await self::database();
        $note = self::note($db, 1, 'post', 1);
        await $note->save();
        $relation = $note->subjectRelation();

        self::assertSame(0, await $relation->count());
        self::assertFalse(await $relation->exists());
        await $relation->touch();
        self::assertSame(1, await Models\Notes::query($db)->count());
        self::assertTrue(
            (await $relation->getResults()) is Models\NotesSubjectPost,
        );
    }

    // From DatabaseEloquentBuilderTest: testWhereMorphedTo,
    // testWhereMorphedToNull, testWhereNotMorphedTo, testOrWhereMorphedTo,
    // testOrWhereMorphedToNull and testOrWhereNotMorphedTo, run against
    // stored notes instead of compared SQL strings.
    public async function testWhereMorphedTo(): Awaitable<void> {
        $db = await self::database();
        await self::note($db, 1, 'post', 1)->save();
        await self::note($db, 2, 'member', 1)->save();
        await self::note($db, 3, null, null)->save();
        $relation = self::note($db, 9, null, null)->subjectRelation();
        $post =
            new Models\NotesSubjectPost(await Models\Posts::findOrFail(1, $db));
        $member = new Models\NotesSubjectMember(
            await Models\Users::findOrFail(1, $db),
        );
        $ids = async (Models\NotesQuery $query) ==>
            await $query->orderBy(#id)->pluck(#id);

        self::assertSame(
            vec[1],
            await $ids(
                Models\Notes::query($db)->whereMorphedTo($relation, $post),
            ),
        );
        self::assertSame(
            vec[3],
            await $ids(
                Models\Notes::query($db)->whereMorphedTo($relation, null),
            ),
        );
        self::assertSame(
            vec[2, 3],
            await $ids(
                Models\Notes::query($db)->whereNotMorphedTo($relation, $post),
            ),
        );
        self::assertSame(
            vec[1, 2],
            await $ids(
                Models\Notes::query($db)->whereNotMorphedTo($relation, null),
            ),
        );
        self::assertSame(
            vec[1, 2],
            await $ids(
                Models\Notes::query($db)
                    ->whereMorphedTo($relation, $post)
                    ->orWhereMorphedTo($relation, $member),
            ),
        );
        self::assertSame(
            vec[1, 3],
            await $ids(
                Models\Notes::query($db)
                    ->whereMorphedTo($relation, $post)
                    ->orWhereMorphedTo($relation, null),
            ),
        );
        self::assertSame(
            vec[1, 3],
            await $ids(
                Models\Notes::query($db)
                    ->where(#id, 1)
                    ->orWhereNotMorphedTo($relation, $member),
            ),
        );
    }

    private static async function database(): Awaitable<Connection> {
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
        return $db;
    }

    private static function note(
        Connection $db,
        int $id,
        ?string $type,
        ?int $key,
    ): Models\Notes {
        $note = new Models\Notes($db, shape('id' => $id, 'body' => 'Note'));
        $note->subject_type = $type;
        $note->subject_id = $key;
        return $note;
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_morph_to_test(): Awaitable<void> {
    await (new DatabaseEloquentMorphToTest())->run();
}
