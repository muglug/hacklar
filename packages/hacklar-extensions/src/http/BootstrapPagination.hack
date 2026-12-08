namespace Hacklar;

use namespace HH\Lib\C;
use type Facebook\XHP\Core\{frag, node};
use type Facebook\XHP\HTML\{a, li, nav, span, ul};
use type Illuminate\Pagination\PaginationLink;

/**
 * The Bootstrap pagination views of Laravel's useBootstrapThree(),
 * useBootstrapFour() and useBootstrapFive(), as PaginationView renderers
 * of the paginator's links: Laravel's bootstrap-*.blade.php markup, with
 * Laravel's English pagination lines rather than translated ones. Bootstrap 5 uses the Bootstrap 4 list; its
 * "Showing x to y of z results" summary is left out.
 */
abstract final class BootstrapPagination {
    // Laravel's English pagination.previous and pagination.next lines.
    const string PREVIOUS = "\u{00AB} Previous";
    const string NEXT = "Next \u{00BB}";

    // The numbered view: Laravel's bootstrap-3 (no item classes) or
    // bootstrap-4 and bootstrap-5 (page-item and page-link).
    public static function view(bool $itemClasses): PaginationView {
        return (
            PaginationNavigation $paginator,
            vec<PaginationLink> $links,
            dict<string, mixed> $_data,
        ): node ==> {
            if (!$paginator->hasPages()) return <frag />;
            $items = vec[];
            $last = C\count($links) - 1;
            foreach ($links as $index => $link) {
                if ($index === 0 || $index === $last) {
                    $items[] = self::edge($link, $index === 0, $itemClasses);
                } else if (!Shapes::keyExists($link, 'page')) {
                    $items[] = self::item(
                        $itemClasses,
                        'disabled',
                        self::text($itemClasses, $link['label']),
                        true,
                    );
                } else if ($link['active']) {
                    $items[] =
                        <li
                            class={self::classes($itemClasses, 'active')}
                            aria-current="page">
                            {self::text($itemClasses, $link['label'])}
                        </li>;
                } else {
                    $items[] = self::item(
                        $itemClasses,
                        null,
                        self::anchor(
                            $itemClasses,
                            $link['url'] ?? '',
                            $link['label'],
                        ),
                    );
                }
            }
            return <nav><ul class="pagination">{$items}</ul></nav>;
        };
    }

    // The simple view: Previous and Next links, Laravel's
    // simple-bootstrap-* views.
    public static function simpleView(bool $itemClasses): PaginationView {
        return (
            PaginationNavigation $paginator,
            vec<PaginationLink> $links,
            dict<string, mixed> $_data,
        ): node ==> {
            if (!$paginator->hasPages()) return <frag />;
            $items = vec[];
            foreach ($links as $index => $link) {
                $url = $link['url'];
                $label = $index === 0 ? self::PREVIOUS : self::NEXT;
                $items[] = $url is null
                    ? self::item(
                        $itemClasses,
                        'disabled',
                        self::text($itemClasses, $label),
                        true,
                    )
                    : self::item(
                        $itemClasses,
                        null,
                        self::anchor(
                            $itemClasses,
                            $url,
                            $label,
                            $index === 0 ? 'prev' : 'next',
                        ),
                    );
            }
            return <nav><ul class="pagination">{$items}</ul></nav>;
        };
    }

    // The Previous or Next arrow of the numbered view.
    private static function edge(
        PaginationLink $link,
        bool $previous,
        bool $itemClasses,
    ): node {
        $arrow = $previous ? "\u{2039}" : "\u{203A}";
        $label = $previous ? self::PREVIOUS : self::NEXT;
        $url = $link['url'];
        if ($url is null) {
            $text = $itemClasses
                ? <span class="page-link" aria-hidden="true">{$arrow}</span>
                : <span aria-hidden="true">{$arrow}</span>;
            return
                <li
                    class={self::classes($itemClasses, 'disabled')}
                    aria-disabled="true"
                    aria-label={$label}>
                    {$text}
                </li>;
        }
        $anchor = $itemClasses
            ? <a
                class="page-link"
                href={$url}
                rel={$previous ? 'prev' : 'next'}
                aria-label={$label}>
                {$arrow}
            </a>
            : <a
                href={$url}
                rel={$previous ? 'prev' : 'next'}
                aria-label={$label}>
                {$arrow}
            </a>;
        return self::item($itemClasses, null, $anchor);
    }

    private static function item(
        bool $itemClasses,
        ?string $state,
        node $child,
        bool $disabled = false,
    ): node {
        $class = self::classes($itemClasses, $state);
        if ($disabled)
            return <li class={$class} aria-disabled="true">{$child}</li>;
        return $class === ''
            ? <li>{$child}</li>
            : <li class={$class}>{$child}</li>;
    }

    private static function classes(bool $itemClasses, ?string $state): string {
        if (!$itemClasses) return $state ?? '';
        return $state is null ? 'page-item' : 'page-item '.$state;
    }

    private static function text(bool $itemClasses, string $label): node {
        return $itemClasses
            ? <span class="page-link">{$label}</span>
            : <span>{$label}</span>;
    }

    private static function anchor(
        bool $itemClasses,
        string $url,
        string $label,
        ?string $rel = null,
    ): node {
        if ($itemClasses)
            return $rel is null
                ? <a class="page-link" href={$url}>{$label}</a>
                : <a class="page-link" href={$url} rel={$rel}>{$label}</a>;
        return $rel is null
            ? <a href={$url}>{$label}</a>
            : <a href={$url} rel={$rel}>{$label}</a>;
    }
}
