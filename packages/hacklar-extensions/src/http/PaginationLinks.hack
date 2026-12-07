namespace Hacklar;

use type Facebook\XHP\Core\{frag, node};
use type Facebook\XHP\HTML\{a, li, nav, span, ul};
use type Illuminate\Pagination\{LengthAwarePaginator, PaginationLink};

interface PaginationNavigation {
    public function hasPages(): bool;
    public function previousPageUrl(): ?string;
    public function nextPageUrl(): ?string;
    public function path(): string;
    public function perPage(): int;
}

type PaginationView = (function(
    PaginationNavigation,
    vec<PaginationLink>,
    dict<string, mixed>,
): node);

final class PaginationLinks {
    private static ?PaginationView $defaultView = null;
    private static ?PaginationView $defaultSimpleView = null;

    public static function defaultView(?PaginationView $view): void {
        self::$defaultView = $view;
    }

    public static function defaultSimpleView(?PaginationView $view): void {
        self::$defaultSimpleView = $view;
    }

    public static function render<TItem>(
        LengthAwarePaginator<TItem> $paginator,
        ?PaginationView $view = null,
        dict<string, mixed> $data = dict[],
    ): node {
        $view ??= self::$defaultView;
        if ($view is null && !$paginator->hasPages()) return <frag />;
        return self::renderView(
            $paginator,
            $paginator->linkCollection(),
            $view,
            $data,
        );
    }

    public static function renderSimple(
        PaginationNavigation $paginator,
        ?PaginationView $view,
        dict<string, mixed> $data,
    ): node {
        $view ??= self::$defaultSimpleView;
        if ($view is null && !$paginator->hasPages()) return <frag />;
        return self::renderView(
            $paginator,
            vec[
                shape(
                    'url' => $paginator->previousPageUrl(),
                    'label' => 'Previous',
                    'page' => null,
                    'active' => false,
                ),
                shape(
                    'url' => $paginator->nextPageUrl(),
                    'label' => 'Next',
                    'page' => null,
                    'active' => false,
                ),
            ],
            $view,
            $data,
        );
    }

    private static function renderView(
        PaginationNavigation $paginator,
        vec<PaginationLink> $links,
        ?PaginationView $view,
        dict<string, mixed> $data,
    ): node {
        if ($view is nonnull) return $view($paginator, $links, $data);

        $items = vec[];
        foreach ($links as $link) {
            $items[] = <li>{self::link($link)}</li>;
        }
        return <nav aria-label="Pagination"><ul>{$items}</ul></nav>;
    }

    private static function link(PaginationLink $link): node {
        $label = $link['label'];
        if ($link['active'])
            return <span aria-current="page">{$label}</span>;
        $url = $link['url'];
        if ($url is nonnull) return <a href={$url}>{$label}</a>;
        if (!Shapes::keyExists($link, 'page'))
            return <span aria-hidden="true">{$label}</span>;
        return <span aria-disabled="true">{$label}</span>;
    }
}
