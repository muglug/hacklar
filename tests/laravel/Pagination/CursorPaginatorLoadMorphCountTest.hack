namespace Hacklar\Test\Laravel\Pagination;

use namespace App\Models;
use type Hacklar\Test\Laravel\Integration\Database\EloquentMorphLazyEagerLoadingTest as Fixtures
;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Pagination\CursorPaginator;

/**
 * Port of laravel/framework tests/Pagination/CursorPaginatorLoadMorphCountTest.php.
 *
 * Laravel checks with a collection double that the paginator forwards
 * loadMorphCount() to its collection; here the paginator holds generated
 * Notes over an in-memory SQLite database and the test checks the counts
 * loaded on the morph targets. loadMorphCount() takes the morph-to label and
 * a target picking one morph type's model, then that model's relation
 * labels, in place of Laravel's class-name => relations map (one call per
 * morph type).
 */
final class CursorPaginatorLoadMorphCountTest extends TestCase {
    public async function testCollectionLoadMorphCountCanChainOnThePaginator(
    ): Awaitable<void> {
        $db = await Fixtures::database();
        $p = new CursorPaginator(await Models\Notes::query($db)->get(), 2);

        self::assertSame(
            $p,
            await $p->loadMorphCount(#subject, Fixtures::post<>, #notes),
        );
        $post = Fixtures::post($p->items()[0]->getRelation(#subject));
        self::assertSame(
            1,
            $post?->getAggregate(Models\Posts::relation(#notes)->count()),
        );
    }
}

<<__EntryPoint>>
async function laravel_pagination_cursor_paginator_load_morph_count_test(
): Awaitable<void> {
    await (new CursorPaginatorLoadMorphCountTest())->run();
}
