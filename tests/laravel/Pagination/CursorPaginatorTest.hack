namespace Hacklar\Test\Laravel\Pagination;

use namespace HH\Lib\{Str, Vec};
use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type Illuminate\Pagination\{Cursor, CursorPaginator};

/**
 * Port of laravel/framework tests/Pagination/CursorPaginatorTest.php.
 *
 * An empty Collection becomes an empty vec.
 *
 * Left out: the assertInstanceOf checks in testCanTransformPaginatorItems
 * and testReturnEmptyCursorWhenItemsAreEmpty — the type checker guarantees
 * them.
 */
final class CursorPaginatorTest extends TestCase {
    <<__Override>>
    public function tests(): TestCaseList {
        return vec[
            tuple(
                'testReturnsRelevantContextInformation',
                async () ==> $this->testReturnsRelevantContextInformation(),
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
                'testCursorPaginatorOnFirstAndLastPage',
                async () ==> $this->testCursorPaginatorOnFirstAndLastPage(),
            ),
            tuple(
                'testItemsAreConsistentlyReindexedForNextAndPreviousPages',
                async () ==> $this
                    ->testItemsAreConsistentlyReindexedForNextAndPreviousPages(),
            ),
            tuple(
                'testReturnEmptyCursorWhenItemsAreEmpty',
                async () ==> $this->testReturnEmptyCursorWhenItemsAreEmpty(),
            ),
            tuple(
                'testCursorPaginatorToJson',
                async () ==> $this->testCursorPaginatorToJson(),
            ),
            tuple(
                'testCursorPaginatorToPrettyJson',
                async () ==> $this->testCursorPaginatorToPrettyJson(),
            ),
            tuple(
                'testItRetrievesThePaginatorOptions',
                async () ==> $this->testItRetrievesThePaginatorOptions(),
            ),
        ];
    }

    public function testReturnsRelevantContextInformation(): void {
        $p = new CursorPaginator(
            vec[dict['id' => 1], dict['id' => 2], dict['id' => 3]],
            2,
            null,
            shape(
                'parameters' => vec['id'],
            ),
        );

        self::assertTrue($p->hasPages());
        self::assertTrue($p->hasMorePages());
        self::assertEquals(vec[dict['id' => 1], dict['id' => 2]], $p->items());

        $pageInfo = dict[
            'data' => vec[dict['id' => 1], dict['id' => 2]],
            'path' => '/',
            'per_page' => 2,
            'next_cursor' => self::getCursor(dict['id' => 2]),
            'next_page_url' => '/?cursor='.self::getCursor(dict['id' => 2]),
            'prev_cursor' => null,
            'prev_page_url' => null,
        ];

        self::assertEquals($pageInfo, $p->toArray());
    }

    public function testPaginatorRemovesTrailingSlashes(): void {
        $p = new CursorPaginator(
            vec[dict['id' => 4], dict['id' => 5], dict['id' => 6]],
            2,
            null,
            shape(
                'path' => 'http://website.com/test/',
                'parameters' => vec['id'],
            ),
        );

        self::assertSame(
            'http://website.com/test?cursor='.self::getCursor(dict['id' => 5]),
            $p->nextPageUrl(),
        );
    }

    public function testPaginatorGeneratesUrlsWithoutTrailingSlash(): void {
        $p = new CursorPaginator(
            vec[dict['id' => 4], dict['id' => 5], dict['id' => 6]],
            2,
            null,
            shape(
                'path' => 'http://website.com/test',
                'parameters' => vec['id'],
            ),
        );

        self::assertSame(
            'http://website.com/test?cursor='.self::getCursor(dict['id' => 5]),
            $p->nextPageUrl(),
        );
    }

    public function testPaginatorReturnsPath(): void {
        $p = new CursorPaginator(
            vec[dict['id' => 4], dict['id' => 5], dict['id' => 6]],
            2,
            null,
            shape(
                'path' => 'http://website.com/test',
                'parameters' => vec['id'],
            ),
        );

        self::assertSame('http://website.com/test', $p->path());
    }

    public function testCanTransformPaginatorItems(): void {
        $items = vec[dict['id' => 4], dict['id' => 5], dict['id' => 6]];
        $p = new CursorPaginator<dict<string, int>>(
            $items,
            2,
            null,
            shape(
                'path' => 'http://website.com/test',
                'parameters' => vec['id'],
            ),
        );

        $p->through($item ==> {
            $item['id'] = ($item['id'] ?? 0) + 2;

            return $item;
        });

        self::assertSame(vec[dict['id' => 6], dict['id' => 7]], $p->items());
    }

    public function testCursorPaginatorOnFirstAndLastPage(): void {
        $paginator = new CursorPaginator(
            vec[
                dict['id' => 1],
                dict['id' => 2],
                dict['id' => 3],
                dict['id' => 4],
            ],
            2,
            null,
            shape(
                'parameters' => vec['id'],
            ),
        );

        self::assertTrue($paginator->onFirstPage());
        self::assertFalse($paginator->onLastPage());

        $cursor = new Cursor(dict['id' => 3]);
        $paginator = new CursorPaginator(
            vec[dict['id' => 3], dict['id' => 4]],
            2,
            $cursor,
            shape(
                'parameters' => vec['id'],
            ),
        );

        self::assertFalse($paginator->onFirstPage());
        self::assertTrue($paginator->onLastPage());
    }

    public function testItemsAreConsistentlyReindexedForNextAndPreviousPages(
    ): void {
        $next = new CursorPaginator(
            vec[dict['id' => 1], dict['id' => 2], dict['id' => 3]],
            2,
            null,
            shape(
                'parameters' => vec['id'],
            ),
        );

        self::assertSame(vec[0, 1], Vec\keys($next->items()));

        $cursor = new Cursor(dict['id' => 5], false);

        $previous = new CursorPaginator(
            vec[dict['id' => 4], dict['id' => 3], dict['id' => 2]],
            2,
            $cursor,
            shape(
                'parameters' => vec['id'],
            ),
        );

        self::assertSame(vec[0, 1], Vec\keys($previous->items()));
        self::assertSame(
            vec[dict['id' => 3], dict['id' => 4]],
            $previous->items(),
        );
    }

    public function testReturnEmptyCursorWhenItemsAreEmpty(): void {
        $cursor = new Cursor(dict['id' => 25], true);

        $p = new CursorPaginator(
            vec<dict<string, int>>[],
            25,
            $cursor,
            shape(
                'path' => 'http://website.com/test',
                'cursorName' => 'cursor',
                'parameters' => vec['id'],
            ),
        );

        self::assertSame(
            dict[
                'data' => vec[],
                'path' => 'http://website.com/test',
                'per_page' => 25,
                'next_cursor' => null,
                'next_page_url' => null,
                'prev_cursor' => null,
                'prev_page_url' => null,
            ],
            $p->toArray(),
        );
    }

    public function testCursorPaginatorToJson(): void {
        $paginator = new CursorPaginator(
            vec[
                dict['id' => 1],
                dict['id' => 2],
                dict['id' => 3],
                dict['id' => 4],
            ],
            2,
            null,
        );
        $results = $paginator->toJson();
        $expected = \json_encode($paginator->toArray()) as string;

        self::assertEquals(\json_decode($expected), \json_decode($results));
        self::assertSame($expected, $results);
    }

    public function testCursorPaginatorToPrettyJson(): void {
        $paginator = new CursorPaginator(
            vec[
                dict['id' => '1'],
                dict['id' => '2'],
                dict['id' => '3'],
                dict['id' => '4'],
            ],
            2,
            null,
        );
        $results = $paginator->toPrettyJson();
        $expected = $paginator->toJson(\JSON_PRETTY_PRINT);

        self::assertEquals(\json_decode($expected), \json_decode($results));
        self::assertSame($expected, $results);
        self::assertTrue(Str\contains($results, "\n"));
        self::assertTrue(Str\contains($results, '    '));

        $results = $paginator->toPrettyJson(\JSON_NUMERIC_CHECK);
        self::assertTrue(Str\contains($results, "\n"));
        self::assertTrue(Str\contains($results, '    '));
        self::assertTrue(Str\contains($results, '"id": 1'));
    }

    private static function getCursor(
        dict<string, \HackCompat\Scalar> $params,
    ): string {
        return (new Cursor($params, true))->encode();
    }

    public function testItRetrievesThePaginatorOptions(): void {
        $options = shape(
            'path' => 'http://website.com/test',
            'parameters' => vec['id'],
        );
        $p = new CursorPaginator(
            vec[dict['id' => 4], dict['id' => 5], dict['id' => 6]],
            2,
            null,
            $options,
        );

        self::assertSame($p->getOptions(), $options);
    }
}

<<__EntryPoint>>
async function laravel_pagination_cursor_paginator_test(): Awaitable<void> {
    await (new CursorPaginatorTest())->run();
}
