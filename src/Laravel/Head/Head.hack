namespace Laravel\Head;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\Core\frag;
use type Facebook\XHP\HTML\{link, meta, script, title};
use type Facebook\XHP\HTML\head as x_head;
use namespace HH\Lib\Regex;
// Manufacture fresh nodes so a Head can be shared by requests. XHP nodes
// are rendered once and consume their child tree when rendered.
final class Head {
    private dict<string, (function(): Core\node)> $tags = dict[];
    public function __construct(private string $title) {}

    public function titled(string $title): \Laravel\Head\Head {
        $page = clone $this;
        $page->title = $title;
        return $page;
    }

    public function meta(
        string $name,
        string $content,
        bool $property = false,
    ): \Laravel\Head\Head {
        invariant(
            Regex\matches($name, re'/^[A-Za-z][A-Za-z0-9:_-]*$/D'),
            'Invalid meta name',
        );
        $key = ($property ? 'property:' : 'name:').$name;
        $page = clone $this;
        $page->tags[$key] = () ==> $property
            ? <meta property={$name} content={$content} />
            : <meta name={$name} content={$content} />;
        return $page;
    }

    public function link(string $rel, string $url): \Laravel\Head\Head {
        invariant(
            Regex\matches($rel, re'/^[a-z][a-z-]*$/D'),
            'Invalid link relation',
        );
        invariant(
            Regex\matches(
                $url,
                re'~^(?:https?://|/(?!/)|\./)[^\x00-\x20\x7f\\\\]*$~iD',
            ),
            'Expected a web link',
        );
        $page = clone $this;
        $key = $rel === 'canonical' ? $rel : $rel.':'.$url;
        $page->tags['link:'.$key] = () ==> <link rel={$rel} href={$url} />;
        return $page;
    }

    public function structured(
        string $key,
        dict<string, mixed> $data,
    ): \Laravel\Head\Head {
        $error = null;
        $json = \json_encode_with_error(
            $data,
            inout $error,
            \JSON_HEX_TAG | \JSON_HEX_AMP | \JSON_HEX_APOS | \JSON_HEX_QUOT,
        );
        invariant(
            $error is null && $json is string,
            'Cannot encode structured data',
        );
        $page = clone $this;
        $page->tags['json:'.$key] = () ==>
            <script type="application/ld+json">{$json}</script>;
        return $page;
    }

    public function withAssets(
        \Illuminate\Foundation\Vite $assets,
        vec<string> $entries,
        ?string $nonce = null,
    ): \Laravel\Head\Head {
        $page = clone $this;
        $page->tags['vite'] = () ==> {
            $rendered = $assets->render($entries, $nonce);
            return <frag>{$rendered['tags']}</frag>;
        };
        return $page;
    }

    public function element(): x_head {
        $result =
            <x_head>
                <meta charset="utf-8" />
                <title>{$this->title}</title>
            </x_head>;
        foreach ($this->tags as $tag)
            $result->appendChild($tag());
        return $result;
    }
}
