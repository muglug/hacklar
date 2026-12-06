namespace Lara\Test;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Pagination\{
    CursorPaginator,
    LengthAwarePaginator,
    Paginator,
    UrlWindow,
};

function pagination_url_windows(): void {
    $small = UrlWindow::make(new LengthAwarePaginator(vec[], 13, 1, 7));
    invariant(
        Vec\keys($small['first'] ?? dict[]) ===
            vec[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13] &&
            $small['slider'] is null &&
            $small['last'] is null,
        'A small paginator displays every page',
    );
    $first = UrlWindow::make(new LengthAwarePaginator(vec[], 14, 1, 1));
    $last = UrlWindow::make(new LengthAwarePaginator(vec[], 20, 1, 20));
    invariant(
        Vec\keys($first['first'] ?? dict[]) ===
            vec[1, 2, 3, 4, 5, 6, 7, 8, 9, 10] &&
            $first['slider'] is null &&
            Vec\keys($first['last'] ?? dict[]) === vec[13, 14] &&
            Vec\keys($last['first'] ?? dict[]) === vec[1, 2] &&
            $last['slider'] is null &&
            Vec\keys($last['last'] ?? dict[]) ===
                vec[11, 12, 13, 14, 15, 16, 17, 18, 19, 20],
        'At either edge only the opposite end is separated',
    );
    $page = new LengthAwarePaginator(vec[], 40, 1, 20);
    $middle = UrlWindow::make($page);
    invariant(
        Vec\keys($middle['first'] ?? dict[]) === vec[1, 2] &&
            Vec\keys($middle['slider'] ?? dict[]) ===
                vec[17, 18, 19, 20, 21, 22, 23] &&
            Vec\keys($middle['last'] ?? dict[]) === vec[39, 40],
        'The middle set contains neighboring pages and the first and last sets',
    );
    $narrow = UrlWindow::make($page->onEachSide(0));
    invariant(
        $narrow['slider'] === dict[20 => '/?page=20'],
        'A zero-width window still displays the current page',
    );
    $wide = UrlWindow::make(
        (new LengthAwarePaginator(vec[], 16, 1))->onEachSide(5),
    );
    invariant(
        C\count($wide['first'] ?? dict[]) === 16 && $wide['last'] is null,
        'The small-page cutoff follows the configured number of neighbors',
    );
}

async function pagination_link_collection(): Awaitable<void> {
    $page = new LengthAwarePaginator(
        vec[5, 6],
        10,
        2,
        3,
        shape(
            'path' => '/people?fixed=yes',
            'query' => dict['search' => 'a & b'],
            'pageName' => 'p',
            'fragment' => 'items',
        ),
    );
    $page->appends(dict['p' => 99, 'sort' => 'name']);
    $range = $page->getUrlRange(3, 1);
    $url = '/people?fixed=yes&search=a%20%26%20b&sort=name&p=3#items';
    invariant(
        Vec\keys($range) === vec[3, 2, 1] && ($range[3] ?? null) === $url,
        'Ranges support descending pages and use the existing encoded URLs',
    );
    invariant(
        $page->getUrlRange(\PHP_INT_MAX, \PHP_INT_MAX) ===
            dict[\PHP_INT_MAX => $page->url(\PHP_INT_MAX)],
        'An inclusive range can end at the highest representable page',
    );
    $links = $page->linkCollection();
    invariant(
        Vec\map($links, $link ==> $link['label']) ===
            vec['Previous', '1', '2', '3', '4', '5', 'Next'] &&
            $links[0] ===
                shape(
                    'url' => $page->url(2),
                    'label' => 'Previous',
                    'page' => 2,
                    'active' => false,
                ) &&
            $links[3] ===
                shape(
                    'url' => $url,
                    'label' => '3',
                    'page' => 3,
                    'active' => true,
                ) &&
            $links[6] ===
                shape(
                    'url' => $page->url(4),
                    'label' => 'Next',
                    'page' => 4,
                    'active' => false,
                ),
        'The collection includes typed page numbers and active metadata',
    );
    $html = await $page->links()->toStringAsync();
    invariant(
        Str\contains($html, '<nav aria-label="Pagination">') &&
            Str\contains($html, 'aria-current="page">3') &&
            Str\contains(
                $html,
                'href="/people?fixed=yes&amp;search=a%20%26%20b&amp;sort=name&amp;p=4#items"',
            ),
        'The navigation marks the current page and escapes URLs',
    );
}

async function pagination_edge_links(): Awaitable<void> {
    $beginning = new LengthAwarePaginator(vec[], 20, 1, 1);
    $links = $beginning->linkCollection();
    $previous = C\firstx($links);
    invariant(
        $previous ===
            shape(
                'url' => null,
                'label' => 'Previous',
                'page' => null,
                'active' => false,
            ) &&
            $links[11] ===
                shape(
                    'url' => null,
                    'label' => '...',
                    'active' => false,
                ),
        'Controls name their absent destination while separators omit page metadata',
    );
    $html = await $beginning->render()->toStringAsync();
    invariant(
        Str\contains($html, 'aria-disabled="true">Previous') &&
            Str\contains($html, 'aria-hidden="true">...'),
        'Disabled controls and separators are noninteractive',
    );
    $end = new LengthAwarePaginator(vec[], 20, 1, 20);
    $next = C\lastx($end->linkCollection());
    invariant(
        $next ===
            shape(
                'url' => null,
                'label' => 'Next',
                'page' => null,
                'active' => false,
            ),
        'The final page disables Next',
    );
    $empty = new LengthAwarePaginator(vec[], 0, 1);
    $emptyLinks = $empty->linkCollection();
    $emptyHtml = await $empty->render()->toStringAsync();
    $outOfRange = new LengthAwarePaginator(vec[], 2, 1, 6);
    $outOfRangeLinks = $outOfRange->linkCollection();
    invariant(
        C\count($emptyLinks) === 3 &&
            $emptyLinks[1]['active'] &&
            $emptyHtml === '' &&
            !C\any($outOfRangeLinks, $link ==> $link['active']) &&
            C\firstx($outOfRangeLinks)['url'] === $outOfRange->url(5),
        'An empty result has page metadata but no navigation and current pages are not clamped to the last',
    );
}

function pagination_query_fragments(): void {
    $offset = new LengthAwarePaginator(
        vec[1],
        2,
        1,
        1,
        shape(
            'path' => '/people',
            'query' => dict['fixed' => 'yes'],
            'fragment' => 'results',
            'pageName' => 'p',
        ),
    );
    $cursor = new CursorPaginator(
        vec[1],
        1,
        null,
        shape(
            'path' => '/people',
            'query' => dict['fixed' => 'yes'],
            'fragment' => 'results',
            'cursorName' => 'position',
        ),
    );
    Paginator::queryStringResolver(
        () ==> dict[
            'p' => 99,
            'position' => 'old',
            'search' => 'a & b',
        ],
    );
    try {
        invariant(
            $offset->withQueryString()->url(2) ===
                '/people?fixed=yes&position=old&search=a%20%26%20b&p=2#results' &&
                $cursor->withQueryString()->url(null) ===
                    '/people?fixed=yes&p=99&search=a%20%26%20b#results',
            'Shared query resolution preserves fragments and filters while excluding each paginator’s own key',
        );
    } finally {
        Paginator::queryStringResolver(null);
    }
}

<<__EntryPoint>>
async function test_pagination_links(): Awaitable<void> {
    pagination_url_windows();
    await pagination_link_collection();
    await pagination_edge_links();
    pagination_query_fragments();
    echo "Pagination link windows passed\n";
}
