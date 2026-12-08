namespace HackCompat\View\Engines;

use type HackCompat\View\ViewRegistry;

/**
 * Renders views registered as callbacks in the ViewRegistry; it stands in
 * for Laravel's PhpEngine, which includes a PHP template. As PhpEngine
 * does, it closes output buffers the view left open when it throws, so a
 * failed section, push or slot capture does not leak its buffer.
 */
final class CallbackEngine implements \Illuminate\Contracts\View\Engine {
    public function __construct(private ViewRegistry $views) {}

    public async function get(
        string $path,
        dict<string, mixed> $data = dict[],
    ): Awaitable<string> {
        $renderer = $this->views->callbackAt($path);
        $obLevel = \ob_get_level();
        try {
            return await $renderer($data);
        } catch (\Throwable $e) {
            while (\ob_get_level() > $obLevel) {
                \ob_end_clean();
            }
            throw $e;
        }
    }
}
