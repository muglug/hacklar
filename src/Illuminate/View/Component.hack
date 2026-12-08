namespace Illuminate\View;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Contracts\View\ViewData;
use type Illuminate\View\Concerns\ComponentView;

// Laravel's resolveComponentsUsing() callback: the component class and its
// data in, the component out.
type ComponentsResolver = (function(
    classname<Component>,
    dict<string, mixed>,
): Component);

/**
 * Laravel's view component. Hack differences:
 * - render() returns a ComponentView: a view name, a View, an HtmlString,
 *   an XHP node, or a closure from the component data to one of those.
 *   Laravel treats a string that names no view as an inline Blade
 *   template (and RawTemplate likewise); there is no Blade, so a string is
 *   always a view name and literal HTML is an HtmlString or XHP.
 *   resolveView() therefore returns render()'s result unchanged, and there
 *   are no inline-view caches (flushCache() keeps its place for
 *   ViewServiceProvider).
 * - Laravel's data() collects the public properties and methods by
 *   reflection. Hack has no such magic: data() returns componentName and
 *   attributes plus what variables() lists. Override variables() to expose
 *   values, and wrap a method that takes no arguments with
 *   createInvokableVariable() (Laravel does that for zero-argument public
 *   methods). $except and ignoredMethods() still filter the result.
 * - resolve() constructs the component through resolveComponentsUsing();
 *   Laravel's default builds it from its constructor parameters by
 *   reflection or through the container, which Hack cannot do, so without
 *   a resolver resolve() throws. ignoredParameterNames(), which reads the
 *   constructor by reflection for the Blade compiler, is not ported.
 * - factory() resolves the concrete Factory from the container, since
 *   render() returns concrete View instances.
 */
abstract class Component {
    // The properties / methods that should not be exposed to the component.
    protected vec<string> $except = vec[];

    // The component alias name.
    public ?string $componentName = null;

    // The component attributes.
    public ?ComponentAttributeBag $attributes = null;

    // The view factory instance, if any.
    protected static ?Factory $factory = null;

    // The component resolver callback.
    protected static ?ComponentsResolver $componentsResolver = null;

    // Get the view / view contents that represent the component.
    abstract public function render(): ComponentView;

    // Resolve the component instance with the given data.
    public static function resolve(dict<string, mixed> $data): Component {
        $resolver = static::$componentsResolver;
        if ($resolver is nonnull) {
            return $resolver(static::class, $data);
        }

        throw new \LogicException(
            'Component ['.
            nameof static.
            '] cannot be built from its data without reflection; '.
            'register a resolver with Component::resolveComponentsUsing().',
        );
    }

    // Resolve the Blade view or view file that should be used when
    // rendering the component.
    public function resolveView(): ComponentView {
        return $this->render();
    }

    // Get the data that should be supplied to the view.
    public function data(): dict<string, mixed> {
        $attributes = $this->attributes ?? $this->newAttributeBag();
        $this->attributes = $attributes;

        $data = Dict\merge(
            dict[
                'componentName' => $this->componentName,
                'attributes' => $attributes,
            ],
            $this->variables(),
        );

        return Dict\filter_keys($data, $name ==> !$this->shouldIgnore($name));
    }

    /**
     * The values the component exposes to its view, by name: the Hack
     * stand-in for Laravel's public properties and methods.
     */
    protected function variables(): dict<string, mixed> {
        return dict[];
    }

    // Create an invokable, toStringable variable for the given component
    // method.
    protected function createInvokableVariable(
        (function(): mixed) $method,
    ): InvokableComponentVariable {
        return new InvokableComponentVariable($method);
    }

    // Determine if the given property / method should be ignored.
    protected function shouldIgnore(string $name): bool {
        return Str\starts_with($name, '__') ||
            C\contains($this->ignoredMethods(), $name);
    }

    // Get the methods that should be ignored.
    protected function ignoredMethods(): vec<string> {
        return Vec\concat(
            vec[
                'data',
                'render',
                'resolve',
                'resolveView',
                'shouldRender',
                'view',
                'withName',
                'withAttributes',
                'flushCache',
                'forgetFactory',
                'forgetComponentsResolver',
                'resolveComponentsUsing',
            ],
            $this->except,
        );
    }

    // Set the component alias name.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withName(string $name): this {
        $this->componentName = $name;

        return $this;
    }

    // Set the extra attributes that the component should make available.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function withAttributes(dict<string, mixed> $attributes): this {
        $bag = $this->attributes ?? $this->newAttributeBag();
        $this->attributes = $bag;

        $bag->setAttributes($attributes);

        return $this;
    }

    // Get a new attribute bag instance.
    protected function newAttributeBag(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, mixed> $attributes = dict[],
    ): ComponentAttributeBag {
        return new ComponentAttributeBag($attributes);
    }

    // Determine if the component should be rendered.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function shouldRender(): bool {
        return true;
    }

    // Get the evaluated view contents for the given view.
    public function view(
        string $view,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ViewData $data = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, mixed> $mergeData = dict[],
    ): View {
        return $this->factory()->make($view, $data, $mergeData);
    }

    // Get the view factory instance.
    protected function factory(): Factory {
        $factory = static::$factory;
        if ($factory is null) {
            $factory = \Illuminate\Container\Container::getInstance()
                ->get<Factory>();
            static::$factory = $factory;
        }

        return $factory;
    }

    // Flush the component's cached state. There are no reflection or
    // inline-view caches here, so there is nothing to flush.
    public static function flushCache(): void {}

    // Forget the component's factory instance.
    public static function forgetFactory(): void {
        static::$factory = null;
    }

    // Forget the component's resolver callback.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function forgetComponentsResolver(): void {
        static::$componentsResolver = null;
    }

    // Set the callback that should be used to resolve components within
    // views.
    public static function resolveComponentsUsing(
        ?ComponentsResolver $resolver,
    ): void {
        static::$componentsResolver = $resolver;
    }
}
