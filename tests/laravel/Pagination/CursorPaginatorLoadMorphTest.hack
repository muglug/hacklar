namespace Hacklar\Test\Laravel\Pagination;

use namespace App\Models;
use type Hacklar\Test\Laravel\Integration\Database\EloquentMorphLazyEagerLoadingTest as Fixtures
;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Pagination\CursorPaginator;

/**
 * Port of laravel/framework tests/Pagination/CursorPaginatorLoadMorphTest.php.
 *
 * Laravel checks with a collection double that the paginator forwards
 * loadMorph() to its collection; here the paginator holds generated Notes
 * over an in-memory SQLite database and the test checks the relations
 * loaded on the morph targets. loadMorph() and loadMorphCount() take the
 * morph-to label, a target picking one morph type's model and its
 * relations, as Eloquent Collection's do.
 */
final class CursorPaginatorLoadMorphTest extends TestCase {
    public async function testCollectionLoadMorphCanChainOnThePaginator(
    ): Awaitable<void> {
        $db = await Fixtures::database();
        $p = new CursorPaginator(await Models\Notes::query($db)->get(), 2);

        self::assertSame(
            $p,
            await $p->loadMorph(
                Models\NotesRelations::subject,
                Fixtures::post<>,
                Models\PostsRelations::author,
            ),
        );
        $post = Fixtures::post(
            $p->items()[0]->getRelation(Models\NotesRelations::subject),
        );
        self::assertTrue(
            $post?->relationLoaded(Models\PostsRelations::author) ?? false,
        );

        self::assertSame(
            $p,
            await $p->loadMorphCount(
                Models\NotesRelations::subject,
                Fixtures::post<>,
                Models\PostsRelations::notes,
            ),
        );
        self::assertSame(
            1,
            $post?->getAggregate(Models\PostsRelations::notes->count()),
        );
    }
}

<<__EntryPoint>>
async function laravel_pagination_cursor_paginator_load_morph_test(
): Awaitable<void> {
    await (new CursorPaginatorLoadMorphTest())->run();
}
