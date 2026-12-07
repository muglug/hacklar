namespace Hacklar\Test\Laravel\Pagination;

use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\{TestCase, TestCaseList};
use type Illuminate\Pagination\{LengthAwarePaginator, UrlWindow};

/**
 * Port of laravel/framework tests/Pagination/UrlWindowTest.php.
 *
 * Laravel's item arrays are keyed from 1; a paginator's items are a vec
 * here, which the URL window does not look at.
 */
final class UrlWindowTest extends TestCase {
    <<__Override>>
    public function tests(): TestCaseList {
        return vec[
            tuple(
                'testPresenterCanDetermineIfThereAreAnyPagesToShow',
                async () ==>
                    $this->testPresenterCanDetermineIfThereAreAnyPagesToShow(),
            ),
            tuple(
                'testPresenterCanGetAUrlRangeForASmallNumberOfUrls',
                async () ==>
                    $this->testPresenterCanGetAUrlRangeForASmallNumberOfUrls(),
            ),
            tuple(
                'testPresenterCanGetAUrlRangeForAWindowOfLinks',
                async () ==>
                    $this->testPresenterCanGetAUrlRangeForAWindowOfLinks(),
            ),
            tuple(
                'testCustomUrlRangeForAWindowOfLinks',
                async () ==> $this->testCustomUrlRangeForAWindowOfLinks(),
            ),
        ];
    }

    public function testPresenterCanDetermineIfThereAreAnyPagesToShow(): void {
        $p = new LengthAwarePaginator(
            vec['item1', 'item2', 'item3', 'item4'],
            4,
            2,
            2,
        );
        $window = new UrlWindow($p);
        self::assertTrue($window->hasPages());
    }

    public function testPresenterCanGetAUrlRangeForASmallNumberOfUrls(): void {
        $p = new LengthAwarePaginator(
            vec['item1', 'item2', 'item3', 'item4'],
            4,
            2,
            2,
        );
        $window = new UrlWindow($p);
        self::assertEquals(
            dict[
                'first' => dict[1 => '/?page=1', 2 => '/?page=2'],
                'slider' => null,
                'last' => null,
            ],
            $window->get(),
        );
    }

    public function testPresenterCanGetAUrlRangeForAWindowOfLinks(): void {
        $array = vec[];
        for ($i = 1; $i <= 20; $i++) {
            $array[] = 'item'.$i;
        }
        $p = new LengthAwarePaginator($array, C\count($array), 1, 12);
        $window = new UrlWindow($p);
        $slider = dict[];
        for ($i = 9; $i <= 15; $i++) {
            $slider[$i] = '/?page='.$i;
        }

        self::assertEquals(
            dict[
                'first' => dict[1 => '/?page=1', 2 => '/?page=2'],
                'slider' => $slider,
                'last' => dict[19 => '/?page=19', 20 => '/?page=20'],
            ],
            $window->get(),
        );

        // Test Being Near The End Of The List
        $array = vec[];
        for ($i = 1; $i <= 20; $i++) {
            $array[] = 'item'.$i;
        }
        $p = new LengthAwarePaginator($array, C\count($array), 1, 17);
        $window = new UrlWindow($p);
        $last = dict[];
        for ($i = 11; $i <= 20; $i++) {
            $last[$i] = '/?page='.$i;
        }
        self::assertEquals(
            dict[
                'first' => dict[1 => '/?page=1', 2 => '/?page=2'],
                'slider' => null,
                'last' => $last,
            ],
            $window->get(),
        );
    }

    public function testCustomUrlRangeForAWindowOfLinks(): void {
        $array = vec[];
        for ($i = 1; $i <= 20; $i++) {
            $array[] = 'item'.$i;
        }

        $p = new LengthAwarePaginator($array, C\count($array), 1, 8);
        $p->onEachSide(1);
        $window = new UrlWindow($p);

        $slider = dict[];
        for ($i = 7; $i <= 9; $i++) {
            $slider[$i] = '/?page='.$i;
        }

        self::assertEquals(
            dict[
                'first' => dict[1 => '/?page=1', 2 => '/?page=2'],
                'slider' => $slider,
                'last' => dict[19 => '/?page=19', 20 => '/?page=20'],
            ],
            $window->get(),
        );
    }
}

<<__EntryPoint>>
async function laravel_pagination_url_window_test(): Awaitable<void> {
    await (new UrlWindowTest())->run();
}
