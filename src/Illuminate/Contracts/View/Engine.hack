namespace Illuminate\Contracts\View;

// Laravel's view engine contract. Engines render asynchronously, as XHP
// does, and receive the view data as a dict.
interface Engine {
    // Get the evaluated contents of the view.
    public function get(
        string $path,
        dict<string, mixed> $data = dict[],
    ): Awaitable<string>;
}
