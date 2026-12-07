namespace Hacklar\Test;

use namespace HH\Lib\{C, Str, Vec};
use type Facebook\XHP\Core\node;
use type Facebook\XHP\HTML\span;
use type Hacklar\{PaginationNavigation, PaginationView};
use type Illuminate\Pagination\{
    Cursor,
    CursorPaginator,
    LengthAwarePaginator,
    PaginationLink,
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

function pagination_array_export(): void {
    $project = (int $id) ==> shape('public_id' => $id);
    $options = shape(
        'path' => '/people',
        'query' => dict['name' => 'Ada & Grace'],
        'fragment' => 'list',
        'pageName' => 'p',
    );
    $numbered = new LengthAwarePaginator(vec[3, 4], 5, 2, 2, $options);
    $full = $numbered->toArray($project);
    $numberedUrl = '/people?name=Ada%20%26%20Grace&p=';
    invariant(
        $full ===
            shape(
                'current_page' => 2,
                'data' => vec[shape('public_id' => 3), shape('public_id' => 4)],
                'first_page_url' => $numberedUrl.'1#list',
                'from' => 3,
                'last_page' => 3,
                'last_page_url' => $numberedUrl.'3#list',
                'links' => $numbered->linkCollection(),
                'next_page_url' => $numberedUrl.'3#list',
                'path' => '/people',
                'per_page' => 2,
                'prev_page_url' => $numberedUrl.'1#list',
                'to' => 4,
                'total' => 5,
            ) &&
            $numbered->items() === vec[3, 4] &&
            \json_decode(
                $numbered->toJson($project),
                true,
                512,
                \JSON_FB_HACK_ARRAYS,
            ) ===
                $full &&
            Str\contains($numbered->toPrettyJson($project), "\n"),
        'Length-aware pages export projected items, links, counts and bounds',
    );

    $simple = new Paginator(vec[3, 4, 5], 2, 2, $options);
    $simpleArray = $simple->toArray($project);
    $empty = (new Paginator(vec[], 2, 1))->toArray($project);
    invariant(
        $simpleArray['data'] === $full['data'] &&
            $simpleArray['current_page_url'] === $numberedUrl.'2#list' &&
            $simpleArray['next_page_url'] === $numberedUrl.'3#list' &&
            $empty['from'] is null &&
            $empty['to'] is null &&
            $empty['next_page_url'] is null &&
            \json_decode(
                $simple->toJson($project),
                true,
                512,
                \JSON_FB_HACK_ARRAYS,
            ) ===
                $simpleArray &&
            Str\contains($simple->toPrettyJson($project), "\n"),
        'Simple pages trim lookahead rows and export empty boundaries',
    );

    $cursor = new CursorPaginator(
        vec[3, 4, 5],
        2,
        new Cursor(dict['id' => 2]),
        shape(
            'path' => '/entries',
            'query' => dict['sort' => 'id'],
            'cursorName' => 'after',
            'parameters' => vec['id'],
            'parameterResolver' => $id ==> dict['id' => $id],
        ),
    );
    $cursorArray = $cursor->toArray($project);
    $next = $cursorArray['next_cursor'] as nonnull;
    $previous = $cursorArray['prev_cursor'] as nonnull;
    invariant(
        $cursorArray['data'] === $full['data'] &&
            $cursorArray['next_page_url'] === '/entries?sort=id&after='.$next &&
            $cursorArray['prev_page_url'] ===
                '/entries?sort=id&after='.$previous &&
            Cursor::fromEncoded($next)?->parameter('id') === 4 &&
            (
                Cursor::fromEncoded($previous) as nonnull
            )->pointsToPreviousItems() &&
            \json_decode(
                $cursor->toJson($project),
                true,
                512,
                \JSON_FB_HACK_ARRAYS,
            ) ===
                $cursorArray &&
            Str\contains($cursor->toPrettyJson($project), "\n"),
        'Cursor pages export matching position tokens, URLs and visible data',
    );
}

async function pagination_simple_rendering(): Awaitable<void> {
    $options = shape(
        'path' => '/people',
        'query' => dict['filter' => 'one & two'],
        'pageName' => 'p',
        'fragment' => 'results',
    );
    $first = new Paginator(vec[1, 2, 3], 2, 1, $options);
    $last = new Paginator(vec[3], 2, 2, $options);
    $firstHtml = await $first->links()->toStringAsync();
    $lastHtml = await $last->render()->toStringAsync();
    invariant(
        $firstHtml ===
            '<nav aria-label="Pagination"><ul><li><span aria-disabled="true">Previous</span></li>'.
            '<li><a href="/people?filter=one%20%26%20two&amp;p=2#results">Next</a></li></ul></nav>' &&
            $lastHtml ===
                '<nav aria-label="Pagination"><ul><li><a href="/people?filter=one%20%26%20two&amp;p=1#results">Previous</a></li>'.
                '<li><span aria-disabled="true">Next</span></li></ul></nav>',
        'Simple offset controls render only the available direction and preserve filters and fragments',
    );

    $cursorOptions = shape(
        'path' => '/entries',
        'query' => dict['sort' => 'id'],
        'fragment' => 'rows',
        'cursorName' => 'after',
        'parameters' => vec['id'],
        'parameterResolver' => (int $id) ==> dict['id' => $id],
    );
    $back = new CursorPaginator(
        vec[2, 1],
        2,
        new Cursor(dict['id' => 3], false),
        $cursorOptions,
    );
    $end = new CursorPaginator(
        vec[3],
        2,
        new Cursor(dict['id' => 2]),
        $cursorOptions,
    );
    $backHtml = await $back->links()->toStringAsync();
    $endHtml = await $end->render()->toStringAsync();
    $next = (new Cursor(dict['id' => 2]))->encode();
    $previous = (new Cursor(dict['id' => 3], false))->encode();
    invariant(
        Str\contains($backHtml, 'aria-disabled="true">Previous') &&
            Str\contains(
                $backHtml,
                'href="/entries?sort=id&amp;after='.$next.'#rows">Next',
            ) &&
            Str\contains(
                $endHtml,
                'href="/entries?sort=id&amp;after='.$previous.'#rows">Previous',
            ) &&
            Str\contains($endHtml, 'aria-disabled="true">Next') &&
            !Str\contains($backHtml.$endHtml, 'aria-current'),
        'Cursor controls follow each token direction and escape the matching URLs',
    );

    $offsetNoLinks = await (new Paginator(vec[], 2))->links()->toStringAsync();
    $cursorNoLinks = await (new CursorPaginator(vec[1], 2))->render()
        ->toStringAsync();
    invariant(
        $offsetNoLinks === '' && $cursorNoLinks === '',
        'First pages without a continuation render empty fragments',
    );
}

function pagination_view(string $prefix): PaginationView {
    return (
        PaginationNavigation $paginator,
        vec<PaginationLink> $links,
        dict<string, mixed> $data,
    ): node ==> {
        $label = ($data['label'] ?? 'default') as string;
        $summary = Str\join(Vec\map($links, $link ==> $link['label']), ',');
        return
            <span>
                {$prefix.
                    ':'.
                    $label.
                    ':'.
                    $paginator->path().
                    ':'.
                    $paginator->perPage().
                    ':'.
                    $summary}
            </span>;
    };
}

async function pagination_xhp_views(): Awaitable<void> {
    $numbered =
        new LengthAwarePaginator(vec[1], 2, 1, 1, shape('path' => '/numbered'));
    $simple = new Paginator(vec[], 2, 1, shape('path' => '/simple'));
    $cursor =
        new CursorPaginator(vec[1, 2], 1, null, shape('path' => '/cursor'));
    Paginator::defaultView(pagination_view('numbered'));
    Paginator::defaultSimpleView(pagination_view('simple'));
    try {
        $numberedHtml = await $numbered->links(null, dict['label' => 'full'])
            ->toStringAsync();
        $simpleHtml = await $simple->render()->toStringAsync();
        $cursorHtml = await $cursor->links(null, dict['label' => 'shared'])
            ->toStringAsync();
        $override = await $simple
            ->links(pagination_view('override'), dict['label' => '<b>'])
            ->toStringAsync();
        invariant(
            $numberedHtml ===
                '<span>numbered:full:/numbered:1:Previous,1,2,Next</span>' &&
                $simpleHtml ===
                    '<span>simple:default:/simple:2:Previous,Next</span>' &&
                $cursorHtml ===
                    '<span>simple:shared:/cursor:1:Previous,Next</span>' &&
                $override ===
                    '<span>override:&lt;b&gt;:/simple:2:Previous,Next</span>',
            'Defaults distinguish numbered pages and both simple modes, and an explicit XHP view wins',
        );
    } finally {
        Paginator::defaultSimpleView(null);
        Paginator::defaultView(null);
    }

    $restoredNumbered = await $numbered->render()->toStringAsync();
    $restoredSimple = await $simple->links()->toStringAsync();
    $restoredCursor = await $cursor->render()->toStringAsync();
    invariant(
        Str\contains($restoredNumbered, 'aria-current="page">1') &&
            $restoredSimple === '' &&
            Str\contains($restoredCursor, 'aria-disabled="true">Previous'),
        'Clearing each default restores its built-in renderer',
    );
}

function pagination_collection_helpers(): void {
    $page =
        new LengthAwarePaginator(vec[1, 2], 5, 2, 1, shape('path' => '/items'));
    $page->addQuery('sort', 'name')
        // Laravel ignores the current page-name key.
        ->addQuery('page', 9)
        ->fragment('list')
        ->setPageName('p')
        ->setPath('/things')
        ->through($item ==> $item * 10)
        ->onEachSide(3);
    invariant(
        $page->getOptions() ===
            shape(
                'path' => '/things',
                'query' => dict['sort' => 'name'],
                'pageName' => 'p',
                'fragment' => 'list',
            ) &&
            $page->getFragment() === 'list' &&
            $page->items() === vec[10, 20] &&
            $page->url(2) === '/things?sort=name&p=2#list',
        'Options, query and fragment are kept',
    );
    $page->fragment(null)
        ->setCollection(new \Illuminate\Support\Collection(dict[0 => 7]))
        ->onEachSide(3);
    invariant(
        $page->getCollection()->all() === dict[0 => 7] &&
            $page->getFragment() is null &&
            !Shapes::keyExists($page->getOptions(), 'fragment'),
        'The page items can be replaced through a collection',
    );
}

async function pagination_item_access(): Awaitable<void> {
    $page = new Paginator(vec['a', 'b', 'c'], 3, 1, shape('path' => '/p'));
    $page->offsetSet(null, 'd');
    $page->offsetSet(1, 'B');
    $page->offsetSet(4, 'e');
    $page->offsetUnset(0);
    $tapped = new \HH\Lib\Ref(0);
    $page = $page->tap($p ==> {
        $tapped->value = $p->count();
    });
    invariant(
        $page->items() === vec['B', 'c', 'd', 'e'] &&
            $page->offsetExists(3) &&
            !$page->offsetExists(4) &&
            $page->offsetGet(0) === 'B' &&
            $tapped->value === 4,
        'Paginator items are read and written by index',
    );
    $html = await $page->toHtml();
    invariant(
        $html === (await $page->render()->toStringAsync()),
        'toHtml renders the links',
    );

    $cursor = new CursorPaginator(
        vec[1, 2],
        2,
        null,
        shape('path' => '/c', 'parameters' => vec['id']),
    );
    $cursor->addQuery('sort', 'name')
        ->addQuery('position', 'ignored')
        ->setCursorName('position')
        ->fragment('top')
        ->setPath('/cursor')
        ->through($item ==> $item * 10)
        ->tap($c ==> {
            $tapped->value = $c->count();
        })
        ->offsetSet(null, 30);
    $cursor->offsetUnset(1);
    $cursor->setCollection(
        new \Illuminate\Support\Collection(
            dict[0 => $cursor->offsetGet(0) ?? 0, 1 => 30],
        ),
    )
        ->offsetSet(0, 5);
    $cursorHtml = await $cursor->toHtml();
    $cursorRendered = await $cursor->render()->toStringAsync();
    invariant(
        $cursor->getOptions() ===
            shape(
                'path' => '/cursor',
                'query' => dict['sort' => 'name', 'position' => 'ignored'],
                'cursorName' => 'position',
                'parameters' => vec['id'],
                'fragment' => 'top',
            ) &&
            $cursor->getCollection()->all() === dict[0 => 5, 1 => 30] &&
            $cursor->offsetExists(1) &&
            $tapped->value === 2 &&
            $cursor->url(null) === '/cursor?sort=name&position=ignored#top' &&
            $cursorHtml === $cursorRendered,
        'Cursor paginators keep options, items and fragments',
    );
}

<<__EntryPoint>>
async function test_pagination_links(): Awaitable<void> {
    await pagination_item_access();
    pagination_url_windows();
    await pagination_link_collection();
    await pagination_edge_links();
    pagination_query_fragments();
    pagination_array_export();
    await pagination_simple_rendering();
    await pagination_xhp_views();
    pagination_collection_helpers();
    echo "Pagination link windows passed\n";
}
