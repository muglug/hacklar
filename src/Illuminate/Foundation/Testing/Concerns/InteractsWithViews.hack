namespace Illuminate\Foundation\Testing\Concerns;

use type Facebook\XHP\Core\node;
use type HackCompat\View\Engines\XhpEngine;
use type Illuminate\Contracts\View\ViewData;
use type Illuminate\Support\{HtmlString, MessageBag, ViewErrorBag};
use type Illuminate\Testing\{TestComponent, TestView};
use type Illuminate\View\{Component, Factory, View};

/**
 * Laravel's view testing helpers. Hack differences:
 * - view() and component() render asynchronously and must be awaited.
 * - component() takes the component instance; Laravel builds it from its
 *   class and data through the container, which needs reflection.
 * - blade() is not ported: there is no Blade compiler.
 */
trait InteractsWithViews {
    require extends \HackCompat\Testing\TestCase;

    // Provided by InteractsWithTestCaseLifecycle.
    abstract public function app(): \Illuminate\Foundation\Application;

    // Create a new TestView from the given view.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected async function view(
        string $view,
        ViewData $data = dict[],
    ): Awaitable<TestView> {
        return await TestView::make($this->viewFactory()->make($view, $data));
    }

    // Render the given view component.
    protected async function component(
        Component $component,
    ): Awaitable<TestComponent> {
        $data = $component->data();
        $view = $component->resolveView();
        if (
            !(
                $view is string ||
                $view is View ||
                $view is HtmlString ||
                $view is node
            )
        )
            $view = $view($data);
        if ($view is View) {
            $rendered = await $view->with($data)->render();
        } else if ($view is HtmlString) {
            $rendered = $view->toHtml();
        } else if ($view is node) {
            $rendered = await XhpEngine::renderNode($view);
        } else {
            $rendered =
                await $this->viewFactory()->make($view, $data)->render();
        }
        return new TestComponent($component, $rendered);
    }

    // Populate the shared view error bag with the given errors.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function withViewErrors(
        dict<string, vec<string>> $errors,
        string $key = 'default',
    ): this {
        $this->viewFactory()
            ->share(
                'errors',
                (new ViewErrorBag())->put($key, new MessageBag($errors)),
            );
        return $this;
    }

    private function viewFactory(): Factory {
        return $this->app()->get<Factory>();
    }
}
