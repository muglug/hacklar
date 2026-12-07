namespace Laravel\Inertia;

use type Facebook\XHP\HTML\{body, head, script};
// Only the configured SSR service produces these trusted HTML fragments.
// Client page data takes the JSON-encoded script path instead.
final class InertiaSsrMarkup
    implements \Facebook\XHP\AlwaysValidChild, \Facebook\XHP\UnsafeRenderable {
    private function __construct(private string $markup) {}

    public static function fromResponse(
        \Hacklar\ClientResponse $reply,
    ): (\Laravel\Inertia\InertiaSsrMarkup, \Laravel\Inertia\InertiaSsrMarkup) {
        invariant($reply['status'] === 200, 'Inertia rendering failed');
        $result = self::decode($reply['body']);
        $body = ($result['body'] ?? null) as string;
        $parts = ($result['head'] ?? null) as vec<_>;
        $head = '';
        foreach ($parts as $part)
            $head .= $part as string;
        return tuple(new self($head), new self($body));
    }

    private static function decode(string $body): dict<arraykey, mixed> {
        return \json_decode($body, true, 512, \JSON_FB_HACK_ARRAYS)
            as dict<_, _>;
    }

    public async function toHTMLStringAsync(): Awaitable<string> {
        return $this->markup;
    }
}
