namespace Hacklar\Test\Laravel\Pagination;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type Illuminate\Pagination\Paginator;

/**
 * Port of laravel/framework tests/Pagination/PaginatorTest.php.
 *
 * tearDown restores the default current page resolver (null), where
 * Laravel's test sets it to fn () => 1.
 *
 * Left out: the assertInstanceOf in testCanTransformPaginatorItems — the
 * type checker guarantees it.
 */
final class PaginatorTest extends TestCase {
    <<__Override>>
    public function tests(): TestCaseList {
        return vec[
            tuple(
                'testSimplePaginatorReturnsRelevantContextInformation',
                async () ==> $this
                    ->testSimplePaginatorReturnsRelevantContextInformation(),
            ),
            tuple(
                'testPaginatorRemovesTrailingSlashes',
                async () ==> $this->testPaginatorRemovesTrailingSlashes(),
            ),
            tuple(
                'testPaginatorGeneratesUrlsWithoutTrailingSlash',
                async () ==>
                    $this->testPaginatorGeneratesUrlsWithoutTrailingSlash(),
            ),
            tuple(
                'testPaginatorReturnsPath',
                async () ==> $this->testPaginatorReturnsPath(),
            ),
            tuple(
                'testCanTransformPaginatorItems',
                async () ==> $this->testCanTransformPaginatorItems(),
            ),
            tuple(
                'testPaginatorToJson',
                async () ==> $this->testPaginatorToJson(),
            ),
            tuple(
                'testPaginatorToPrettyJson',
                async () ==> $this->testPaginatorToPrettyJson(),
            ),
            tuple(
                'testCurrentPageIsResolvedUsingPageName',
                async () ==> $this->testCurrentPageIsResolvedUsingPageName(),
            ),
            tuple(
                'testItRetrievesThePaginatorOptions',
                async () ==> $this->testItRetrievesThePaginatorOptions(),
            ),
        ];
    }

    <<__Override>>
    protected function tearDown(): void {
        Paginator::currentPageResolver(null);
    }

    public function testSimplePaginatorReturnsRelevantContextInformation(
    ): void {
        $p = new Paginator(vec['item3', 'item4', 'item5'], 2, 2);

        self::assertEquals(2, $p->currentPage());
        self::assertTrue($p->hasPages());
        self::assertTrue($p->hasMorePages());
        self::assertEquals(vec['item3', 'item4'], $p->items());

        $pageInfo = dict[
            'per_page' => 2,
            'current_page' => 2,
            'first_page_url' => '/?page=1',
            'current_page_url' => '/?page=2',
            'next_page_url' => '/?page=3',
            'prev_page_url' => '/?page=1',
            'from' => 3,
            'to' => 4,
            'data' => vec['item3', 'item4'],
            'path' => '/',
        ];

        self::assertEquals($pageInfo, $p->toArray());
    }

    public function testPaginatorRemovesTrailingSlashes(): void {
        $p = new Paginator(
            vec['item1', 'item2', 'item3'],
            2,
            2,
            shape('path' => 'http://website.com/test/'),
        );

        self::assertSame(
            'http://website.com/test?page=1',
            $p->previousPageUrl(),
        );
    }

    public function testPaginatorGeneratesUrlsWithoutTrailingSlash(): void {
        $p = new Paginator(
            vec['item1', 'item2', 'item3'],
            2,
            2,
            shape('path' => 'http://website.com/test'),
        );

        self::assertSame(
            'http://website.com/test?page=1',
            $p->previousPageUrl(),
        );
    }

    public function testPaginatorReturnsPath(): void {
        $p = new Paginator(
            vec['item1', 'item2', 'item3'],
            2,
            2,
            shape('path' => 'http://website.com/test'),
        );

        self::assertSame('http://website.com/test', $p->path());
    }

    public function testCanTransformPaginatorItems(): void {
        $p = new Paginator(
            vec['item1', 'item2', 'item3'],
            3,
            1,
            shape('path' => 'http://website.com/test'),
        );

        $p->through($item ==> Str\slice($item, 4, 1));

        self::assertSame(vec['1', '2', '3'], $p->items());
    }

    public function testPaginatorToJson(): void {
        $p = new Paginator(vec['item1', 'item2', 'item3'], 3, 1);
        $results = $p->toJson();
        $expected = \json_encode($p->toArray()) as string;

        self::assertEquals(\json_decode($expected), \json_decode($results));
        self::assertSame($expected, $results);
    }

    public function testPaginatorToPrettyJson(): void {
        $p = new Paginator(vec['item/1', 'item/2', 'item/3'], 3, 1);
        $results = $p->toPrettyJson();
        $expected = $p->toJson(\JSON_PRETTY_PRINT);

        self::assertEquals(\json_decode($expected), \json_decode($results));
        self::assertSame($expected, $results);
        self::assertTrue(Str\contains($results, "\n"));
        self::assertTrue(Str\contains($results, '    '));
        self::assertTrue(Str\contains($results, 'item\/1'));

        $results = $p->toPrettyJson(\JSON_UNESCAPED_SLASHES);
        self::assertTrue(Str\contains($results, "\n"));
        self::assertTrue(Str\contains($results, '    '));
        self::assertTrue(Str\contains($results, 'item/1'));
    }

    public function testCurrentPageIsResolvedUsingPageName(): void {
        Paginator::currentPageResolver(
            $pageName ==> dict['page' => 3, 'comments' => 2][$pageName],
        );

        $p = new Paginator(
            vec['item1', 'item2', 'item3'],
            2,
            null,
            shape('pageName' => 'comments'),
        );

        self::assertSame(2, $p->currentPage());
    }

    public function testItRetrievesThePaginatorOptions(): void {
        $p = new Paginator(
            vec['item1', 'item2', 'item3'],
            2,
            2,
            shape('path' => 'http://website.com/test'),
        );

        self::assertSame(
            shape('path' => 'http://website.com/test'),
            $p->getOptions(),
        );
    }
}

<<__EntryPoint>>
async function laravel_pagination_paginator_test(): Awaitable<void> {
    await (new PaginatorTest())->run();
}
