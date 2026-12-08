namespace HackCompat\View\Engines;

use namespace Facebook\XHP\{Core, HTML};
use type Facebook\XHP\HTML\doctype;
use type HackCompat\View\ViewRegistry;

/**
 * Renders views registered as XHP in the ViewRegistry: the renderer builds
 * a tree from the view data and the engine renders it. A tree rooted at
 * <html> is rendered as a document, with its doctype.
 */
final class XhpEngine implements \Illuminate\Contracts\View\Engine {
    public function __construct(private ViewRegistry $views) {}

    public async function get(
        string $path,
        dict<string, mixed> $data = dict[],
    ): Awaitable<string> {
        $renderer = $this->views->xhpAt($path);
        return await self::renderNode($renderer($data));
    }

    // Render an XHP tree to HTML; an <html> root becomes a document.
    public static async function renderNode(
        Core\node $node,
    ): Awaitable<string> {
        if ($node is HTML\html)
            return await (<doctype>{$node}</doctype>)->toStringAsync();
        return await $node->toStringAsync();
    }
}
