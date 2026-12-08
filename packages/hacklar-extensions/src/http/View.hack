namespace Hacklar;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\HTML\{body, html};
use type HackCompat\View\Engines\XhpEngine;

/**
 * XHP page responses: page() wraps content in an <html> document with a
 * Head, and render() turns a node into an HTML response with the default
 * Content-Security-Policy. Rendering a node to HTML is
 * HackCompat\View\Engines\XhpEngine::renderNode(), the engine behind
 * XHP views registered with the Illuminate\View factory.
 */
final class View {
    public static function page(
        \Laravel\Head\Head $head,
        Core\node $content,
    ): Awaitable<\Illuminate\Http\Response> {
        return self::render(
            <html lang="en">{$head->element()}<body>{$content}</body></html>,
        );
    }

    public static async function render(
        Core\node $content,
    ): Awaitable<\Illuminate\Http\Response> {
        return new \Illuminate\Http\Response(
            await XhpEngine::renderNode($content),
            200,
            dict[
                'Content-Type' => 'text/html; charset=utf-8',
                'Content-Security-Policy' =>
                    "default-src 'self'; object-src 'none'; frame-ancestors 'none'; base-uri 'none'",
            ],
        );
    }
}
