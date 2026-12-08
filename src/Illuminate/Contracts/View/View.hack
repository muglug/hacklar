namespace Illuminate\Contracts\View;

// with() takes one key and its value, or a dict of data.
case type ViewWith = string | dict<string, mixed>;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's view contract. */
interface View extends \Illuminate\Contracts\Support\Renderable {
    // Get the name of the view.
    public function name(): string;

    // Add a piece of data to the view.
    public function with(ViewWith $key, mixed $value = null): this;

    // Get the array of view data.
    public function getData(): dict<string, mixed>;
}
