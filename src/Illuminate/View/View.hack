namespace Illuminate\View;

use namespace HH\Lib\{C, Str};
use type Illuminate\Contracts\Support\{MessageProvider, Renderable};
use type Illuminate\Contracts\View\{
    Engine,
    View as ViewContract,
    ViewData,
    ViewWith,
};
use type Illuminate\Support\{MessageBag, ViewErrorBag};

// withErrors() takes a message provider or a dict of messages.
case type ViewErrors = MessageProvider | dict<arraykey, mixed>;

// A render() callback: the view and its contents in, replacement contents
// (or null to keep them) out.
type ViewRenderCallback = (function(View, string): ?string);

/**
 * Laravel's View. Hack differences:
 * - Rendering is asynchronous (engines render XHP asynchronously), so
 *   render(), the fragment methods, renderSections(), gatherData() and
 *   toHtml() return awaitables. For the same reason View does not
 *   implement Htmlable, and __toString() joins render(), as the
 *   paginators' __toString() joins their toHtml().
 * - render()'s callback returns replacement contents or null; Laravel's
 *   renderSections() and allFragments() pass callbacks that return arrays,
 *   which here go through the protected renderUsing().
 * - ArrayAccess is the plain offset*() methods, as Hack has index syntax
 *   only on Hack arrays. The __get/__set/__isset/__unset property access,
 *   the with*() magic methods and macros are not ported; use with() and
 *   getData().
 * - The class is final, so component render() results can tell a view
 *   from an XHP node (see Component).
 */
final class View implements ViewContract {
    // The array of view data.
    private dict<string, mixed> $data;

    // Create a new view instance.
    public function __construct(
        private Factory $factory,
        private Engine $engine,
        private string $view,
        private string $path,
        ViewData $data = dict[],
    ) {
        $this->data = $data is dict<_, _> ? $data : $data->toArray();
    }

    // Get a single fragment from the view.
    public function fragment(string $fragment): Awaitable<string> {
        return $this->render(
            ($_view, $_contents) ==> $this->factory->getFragment($fragment),
        );
    }

    // Get the evaluated contents for a given array of fragments or return
    // all fragments.
    public async function fragments(
        ?vec<string> $fragments = null,
    ): Awaitable<string> {
        if ($fragments is null) return await $this->allFragments();
        $contents = '';
        foreach ($fragments as $fragment)
            $contents .= await $this->fragment($fragment);
        return $contents;
    }

    // Get a single fragment from the view, or the whole view.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function fragmentIf(bool $boolean, string $fragment): Awaitable<string> {
        if ($boolean) {
            return $this->fragment($fragment);
        }

        return $this->render();
    }

    // Get the evaluated contents for a given array of fragments, or the
    // whole view.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function fragmentsIf(
        bool $boolean,
        ?vec<string> $fragments = null,
    ): Awaitable<string> {
        if ($boolean) {
            return $this->fragments($fragments);
        }

        return $this->render();
    }

    // Get all fragments as a single string.
    private async function allFragments(): Awaitable<string> {
        $fragments = await $this->renderUsing(
            ($_view, $_contents) ==> $this->factory->getFragments(),
        );
        return Str\join($fragments, '');
    }

    // Get the string contents of the view.
    public async function render(
        ?ViewRenderCallback $callback = null,
    ): Awaitable<string> {
        try {
            $contents = await $this->renderContents();

            $response =
                $callback is nonnull ? $callback($this, $contents) : null;

            // Once we have the contents of the view, we will flush the sections if we are
            // done rendering all views so that there is nothing left hanging over when
            // another view gets rendered in the future by the application developer.
            $this->factory->flushStateIfDoneRendering();

            return $response ?? $contents;
        } catch (\Throwable $e) {
            $this->factory->flushState();

            throw $e;
        }
    }

    // Render the view and return the callback's result, as Laravel's
    // render() does for callbacks that return arrays.
    private async function renderUsing<T>(
        (function(View, string): T) $callback,
    ): Awaitable<T> {
        try {
            $contents = await $this->renderContents();
            $response = $callback($this, $contents);
            $this->factory->flushStateIfDoneRendering();
            return $response;
        } catch (\Throwable $e) {
            $this->factory->flushState();

            throw $e;
        }
    }

    // Get the contents of the view instance.
    protected async function renderContents(): Awaitable<string> {
        // We will keep track of the number of views being rendered so we can flush
        // the section after the complete rendering operation is done. This will
        // clear out the sections for any separate views that may be rendered.
        $this->factory->incrementRender();

        $this->factory->callComposer($this);

        $contents = await $this->getContents();

        // Once we've finished rendering the view, we'll decrement the render count
        // so that each section gets flushed out next time a view is created and
        // no old sections are staying around in the memory of an environment.
        $this->factory->decrementRender();

        return $contents;
    }

    // Get the evaluated contents of the view.
    protected async function getContents(): Awaitable<string> {
        return await $this->engine->get($this->path, await $this->gatherData());
    }

    // Get the data bound to the view instance.
    public async function gatherData(): Awaitable<dict<string, mixed>> {
        $data = $this->factory->getShared();
        foreach ($this->data as $key => $value)
            $data[$key] = $value;

        foreach ($data as $key => $value) {
            if ($value is Renderable) {
                $data[$key] = await $value->render();
            }
        }

        return $data;
    }

    // Get the sections of the rendered view.
    public function renderSections(): Awaitable<dict<string, string>> {
        return $this->renderUsing(
            ($_view, $_contents) ==> $this->factory->getSections(),
        );
    }

    // Add a piece of data to the view.
    public function with(ViewWith $key, mixed $value = null): this {
        if ($key is dict<_, _>) {
            foreach ($key as $name => $item)
                $this->data[$name] = $item;
        } else {
            $this->data[$key] = $value;
        }

        return $this;
    }

    // Add a view instance to the view data.
    public function nest(
        string $key,
        string $view,
        dict<string, mixed> $data = dict[],
    ): this {
        return $this->with($key, $this->factory->make($view, $data));
    }

    // Add validation errors to the view.
    public function withErrors(
        ViewErrors $provider,
        string $bag = 'default',
    ): this {
        return $this->with(
            'errors',
            (new ViewErrorBag())->put($bag, $this->formatErrors($provider)),
        );
    }

    // Parse the given errors into an appropriate value.
    protected function formatErrors(
        ViewErrors $provider,
    ): \Illuminate\Contracts\Support\MessageBag {
        return $provider is MessageProvider
            ? $provider->getMessageBag()
            : new MessageBag($provider);
    }

    // Get the name of the view.
    public function name(): string {
        return $this->getName();
    }

    // Get the name of the view.
    public function getName(): string {
        return $this->view;
    }

    // Get the array of view data.
    public function getData(): dict<string, mixed> {
        return $this->data;
    }

    // Get the path to the view file.
    public function getPath(): string {
        return $this->path;
    }

    // Set the path to the view.
    public function setPath(string $path): void {
        $this->path = $path;
    }

    // Get the view factory instance.
    public function getFactory(): Factory {
        return $this->factory;
    }

    // Get the view's rendering engine.
    public function getEngine(): Engine {
        return $this->engine;
    }

    // Determine if a piece of data is bound.
    public function offsetExists(string $offset): bool {
        return C\contains_key($this->data, $offset);
    }

    // Get a piece of bound data to the view.
    public function offsetGet(string $offset): mixed {
        return $this->data[$offset];
    }

    // Set a piece of data on the view.
    public function offsetSet(string $offset, mixed $value): void {
        $this->with($offset, $value);
    }

    // Unset a piece of data from the view.
    public function offsetUnset(string $offset): void {
        unset($this->data[$offset]);
    }

    // Get content as a string of HTML.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function toHtml(): Awaitable<string> {
        return $this->render();
    }

    // Get the string contents of the view. Rendering is asynchronous, so
    // this joins render().
    public function __toString(): string {
        return \HH\Asio\join($this->render());
    }
}
