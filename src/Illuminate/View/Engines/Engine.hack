namespace Illuminate\View\Engines;

/* HAKANA_IGNORE[UnusedClass] Laravel's base for engines that track the last view. */
abstract class Engine {
    // The view that was last to be rendered.
    protected ?string $lastRendered = null;

    // Get the last view that was rendered.
    public function getLastRendered(): ?string {
        return $this->lastRendered;
    }
}
