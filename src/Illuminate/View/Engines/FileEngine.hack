namespace Illuminate\View\Engines;

use type Illuminate\Filesystem\Filesystem;

// Laravel's FileEngine: the view's file contents, unevaluated.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's engine may be extended. */
class FileEngine implements \Illuminate\Contracts\View\Engine {
    // Create a new file engine instance.
    public function __construct(protected Filesystem $files) {}

    // Get the evaluated contents of the view.
    public async function get(
        string $path,
        /* HAKANA_IGNORE[UnusedParameter] Laravel's engine contract. */
        dict<string, mixed> $data = dict[],
    ): Awaitable<string> {
        return $this->files->get($path);
    }
}
