namespace Hacklar;

use type Facebook\XHP\Core\{frag, node};
use type Facebook\XHP\HTML\{a, li, nav, span, ul};
use type Illuminate\Pagination\{LengthAwarePaginator, PaginationLink};

final class PaginationLinks {
    public static function render<TItem>(
        LengthAwarePaginator<TItem> $paginator,
    ): node {
        if (!$paginator->hasPages()) return <frag />;
        $items = vec[];
        foreach ($paginator->linkCollection() as $link) {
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
