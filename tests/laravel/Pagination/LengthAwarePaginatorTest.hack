namespace Hacklar\Test\Laravel\Pagination;

use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Pagination\LengthAwarePaginator;

// Port of laravel/framework tests/Pagination/LengthAwarePaginatorTest.php
// (complete). Added for this port: jsonSerialize, __toString with and
// without escaping, and the Bootstrap views of useBootstrapFour(),
// useBootstrapThree() and useTailwind().
final class LengthAwarePaginatorTest extends TestCase {
    // Laravel's setUp, run fresh for each test.
    private function p(): LengthAwarePaginator<string> {
        return new LengthAwarePaginator(
            vec['item1', 'item2', 'item3', 'item4'],
            4,
            2,
            2,
            shape('onEachSide' => 5),
        );
    }

    public function testLengthAwarePaginatorGetAndSetPageName(): void {
        $p = $this->p();
        self::assertSame('page', $p->getPageName());

        $p->setPageName('p');
        self::assertSame('p', $p->getPageName());
    }

    public function testLengthAwarePaginatorCanGiveMeRelevantPageInformation(
    ): void {
        $p = $this->p();
        self::assertEquals(2, $p->lastPage());
        self::assertEquals(2, $p->currentPage());
        self::assertTrue($p->hasPages());
        self::assertFalse($p->hasMorePages());
        self::assertEquals(
            vec['item1', 'item2', 'item3', 'item4'],
            $p->items(),
        );
    }

    public function testLengthAwarePaginatorSetCorrectInformationWithNoItems(
    ): void {
        $paginator = new LengthAwarePaginator(vec[], 0, 2, 1);

        self::assertEquals(1, $paginator->lastPage());
        self::assertEquals(1, $paginator->currentPage());
        self::assertFalse($paginator->hasPages());
        self::assertFalse($paginator->hasMorePages());
        self::assertTrue(C\is_empty($paginator->items()));
    }

    public function testLengthAwarePaginatorDoesNotDivideByZeroWhenPerPageIsZero(
    ): void {
        $paginator = new LengthAwarePaginator(
            vec['item1', 'item2', 'item3', 'item4'],
            4,
            0,
            1,
        );

        self::assertSame(4, $paginator->lastPage());
        self::assertSame(0, $paginator->perPage());
    }

    public function testLengthAwarePaginatorOnFirstAndLastPage(): void {
        $paginator = new LengthAwarePaginator(vec['1', '2', '3', '4'], 4, 2, 2);

        self::assertTrue($paginator->onLastPage());
        self::assertFalse($paginator->onFirstPage());

        $paginator = new LengthAwarePaginator(vec['1', '2', '3', '4'], 4, 2, 1);

        self::assertFalse($paginator->onLastPage());
        self::assertTrue($paginator->onFirstPage());
    }

    public function testLengthAwarePaginatorCanGenerateUrls(): void {
        $p = $this->p();
        $p->setPath('http://website.com');
        $p->setPageName('foo');

        self::assertSame('http://website.com', $p->path());

        self::assertSame(
            'http://website.com?foo=2',
            $p->url($p->currentPage()),
        );

        self::assertSame(
            'http://website.com?foo=1',
            $p->url($p->currentPage() - 1),
        );

        self::assertSame(
            'http://website.com?foo=1',
            $p->url($p->currentPage() - 2),
        );
    }

    public function testLengthAwarePaginatorCanGenerateUrlsWithQuery(): void {
        $p = $this->p();
        $p->setPath('http://website.com?sort_by=date');
        $p->setPageName('foo');

        self::assertSame(
            'http://website.com?sort_by=date&foo=2',
            $p->url($p->currentPage()),
        );
    }

    public function testLengthAwarePaginatorCanGenerateUrlsWithoutTrailingSlashes(
    ): void {
        $p = $this->p();
        $p->setPath('http://website.com/test');
        $p->setPageName('foo');

        self::assertSame(
            'http://website.com/test?foo=2',
            $p->url($p->currentPage()),
        );

        self::assertSame(
            'http://website.com/test?foo=1',
            $p->url($p->currentPage() - 1),
        );

        self::assertSame(
            'http://website.com/test?foo=1',
            $p->url($p->currentPage() - 2),
        );
    }

    public function testLengthAwarePaginatorCorrectlyGenerateUrlsWithQueryAndSpaces(
    ): void {
        $p = $this->p();
        $p->setPath('http://website.com?key=value%20with%20spaces');
        $p->setPageName('foo');

        self::assertSame(
            'http://website.com?key=value%20with%20spaces&foo=2',
            $p->url($p->currentPage()),
        );
    }

    public function testJsonSerializeIsTheArrayForm(): void {
        $p = $this->p();
        self::assertSame(\json_encode($p->toArray()), \json_encode($p));
    }

    public function testCastingToStringRendersTheLinks(): void {
        $p = $this->p();
        $html = $p->__toString();
        self::assertTrue(\HH\Lib\Str\contains($html, '<nav'));
        $p->escapeWhenCastingToString();
        self::assertSame(
            \htmlspecialchars($html, \ENT_QUOTES),
            $p->__toString(),
        );
    }

    public function testBootstrapViews(): void {
        try {
            LengthAwarePaginator::useBootstrapFour();
            $html = $this->p()->__toString();
            self::assertTrue(\HH\Lib\Str\contains(
                $html,
                '<li class="page-item active" aria-current="page"><span class="page-link">2</span></li>',
            ));
            self::assertTrue(\HH\Lib\Str\contains(
                $html,
                '<li class="page-item disabled" aria-disabled="true" aria-label="Next',
            ));
            self::assertTrue(\HH\Lib\Str\contains(
                $html,
                '<a class="page-link" href="/?page=1" rel="prev"',
            ));

            LengthAwarePaginator::useBootstrapThree();
            $html = $this->p()->__toString();
            self::assertTrue(\HH\Lib\Str\contains(
                $html,
                '<li class="active" aria-current="page"><span>2</span></li>',
            ));

            $simple =
                new \Illuminate\Pagination\Paginator(vec['a', 'b', 'c'], 2, 1);
            LengthAwarePaginator::useBootstrapFour();
            $html = $simple->__toString();
            self::assertTrue(\HH\Lib\Str\contains(
                $html,
                '<li class="page-item disabled" aria-disabled="true"><span class="page-link">',
            ));
            self::assertTrue(\HH\Lib\Str\contains(
                $html,
                '<a class="page-link" href="/?page=2" rel="next">',
            ));
        } finally {
            LengthAwarePaginator::useTailwind();
        }
        self::assertFalse(
            \HH\Lib\Str\contains($this->p()->__toString(), 'page-item'),
        );
    }

    public function testItRetrievesThePaginatorOptions(): void {
        self::assertSame(shape('onEachSide' => 5), $this->p()->getOptions());
    }
}

<<__EntryPoint>>
async function laravel_pagination_length_aware_paginator_test(
): Awaitable<void> {
    await (new LengthAwarePaginatorTest())->run();
}
