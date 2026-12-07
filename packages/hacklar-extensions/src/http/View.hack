namespace Hacklar;

use namespace Facebook\XHP\{Core, HTML};
use type Facebook\XHP\HTML\{body, doctype, html};
final class View {
    public static function page(
        \Laravel\Head\Head $head,
        Core\node $content,
    ): Awaitable<\Illuminate\Http\Response> {
        return self::render(
            <html lang="en">{$head->element()}<body>{$content}</body></html>,
        );
    }
    public static async function document(HTML\html $page): Awaitable<string> {
        return await (<doctype>{$page}</doctype>)->toStringAsync();
    }
    public static async function render(
        Core\node $content,
    ): Awaitable<\Illuminate\Http\Response> {
        if ($content is HTML\html) $bytes = await self::document($content);
        else $bytes = await $content->toStringAsync();
        return new \Illuminate\Http\Response(200, $bytes, dict[
            'Content-Type' => 'text/html; charset=utf-8',
            'Content-Security-Policy' =>
                "default-src 'self'; object-src 'none'; frame-ancestors 'none'; base-uri 'none'",
        ]);
    }
}
