namespace Hacklar;

final class MaintenanceModeView {
    public function __construct(
        private (function(string, ?string): Awaitable<string>) $render,
    ) {}

    public function render(
        string $view,
        ?string $retryAfter,
    ): Awaitable<string> {
        return ($this->render)($view, $retryAfter);
    }
}
