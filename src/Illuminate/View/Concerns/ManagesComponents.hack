namespace Illuminate\View\Concerns;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Facebook\XHP\Core\node;
use type HackCompat\View\Engines\XhpEngine;
use type Illuminate\Support\HtmlString;
use type Illuminate\View\{ComponentSlot, View};

/**
 * What a component renders: a view name, a view, an HTML string or an XHP
 * tree. Laravel accepts any Htmlable; a Hack case type can hold only one
 * interface variant and an XHP node is already one, so the Htmlable
 * variant is the HtmlString class.
 */
case type ComponentResult = string | View | HtmlString | node;

// A closure that renders the component from its data, slots included.
type ComponentClosure = (function(dict<string, mixed>): ComponentResult);

// A component as startComponent() and Component::render() take it.
case type ComponentView = string | View | HtmlString | node | ComponentClosure;

/**
 * Laravel's ManagesComponents: the component and slot stacks that rendered
 * views drive. Slots are captured with output buffering, as in Laravel.
 * renderComponent() is async because views render asynchronously.
 */
trait ManagesComponents {
    // The components being rendered.
    protected vec<ComponentView> $componentStack = vec[];

    // The original data passed to the component.
    protected dict<int, dict<string, mixed>> $componentData = dict[];

    // The component data for the component that is currently being rendered.
    protected dict<string, mixed> $currentComponentData = dict[];

    // The slot contents for the component.
    protected dict<int, dict<string, mixed>> $slots = dict[];

    // The names of the slots being rendered.
    protected dict<int, vec<(string, dict<string, mixed>)>> $slotStack = dict[];

    abstract public function exists(string $view): bool;

    abstract public function make(
        string $view,
        \Illuminate\Contracts\View\ViewData $data = dict[],
        dict<string, mixed> $mergeData = dict[],
    ): View;

    // Start a component rendering process.
    public function startComponent(
        ComponentView $view,
        dict<string, mixed> $data = dict[],
    ): void {
        if (\ob_start()) {
            $this->componentStack[] = $view;

            $this->componentData[$this->currentComponent()] = $data;

            $this->slots[$this->currentComponent()] = dict[];
        }
    }

    // Get the first view that actually exists from the given list, and
    // start a component.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function startComponentFirst(
        vec<string> $names,
        dict<string, mixed> $data = dict[],
    ): void {
        $name = C\find($names, $item ==> $this->exists($item));

        $this->startComponent($name ?? '', $data);
    }

    // Render the current component.
    public async function renderComponent(): Awaitable<string> {
        $view = C\lastx($this->componentStack);
        $this->componentStack =
            Vec\take($this->componentStack, C\count($this->componentStack) - 1);

        $previousComponentData = $this->currentComponentData;
        $data = $this->componentData();
        $this->currentComponentData = Dict\merge($previousComponentData, $data);

        try {
            $view = self::resolveComponentView($view, $data);

            if ($view is View) {
                return await $view->with($data)->render();
            } else if ($view is HtmlString) {
                return $view->toHtml();
            } else if ($view is node) {
                return await XhpEngine::renderNode($view);
            } else {
                return await $this->make($view, $data)->render();
            }
        } finally {
            $this->currentComponentData = $previousComponentData;
        }
    }

    // Laravel's value($view, $data): call a closure with the data.
    private static function resolveComponentView(
        ComponentView $view,
        dict<string, mixed> $data,
    ): ComponentResult {
        if ($view is string || $view is View || $view is HtmlString)
            return $view;
        if ($view is node) return $view;
        return $view($data);
    }

    // Get the data for the given component.
    protected function componentData(): dict<string, mixed> {
        $defaultSlot = new ComponentSlot(Str\trim(\ob_get_clean() as string));

        $index = C\count($this->componentStack);

        $slots = Dict\merge(
            dict['__default' => $defaultSlot],
            $this->slots[$index] ?? dict[],
        );

        return Dict\merge(
            $this->componentData[$index] ?? dict[],
            dict['slot' => $defaultSlot],
            $this->slots[$index] ?? dict[],
            dict['__laravel_slots' => $slots],
        );
    }

    // Get an item from the component data that exists above the current
    // component.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getConsumableComponentData(
        string $key,
        mixed $default = null,
    ): mixed {
        if (C\contains_key($this->currentComponentData, $key)) {
            return $this->currentComponentData[$key];
        }

        $currentComponent = C\count($this->componentStack);

        if ($currentComponent === 0) {
            return $default;
        }

        for ($i = $currentComponent - 1; $i >= 0; $i--) {
            $data = $this->componentData[$i] ?? dict[];

            if (C\contains_key($data, $key)) {
                return $data[$key];
            }
        }

        return $default;
    }

    /**
     * Start the slot rendering process. Laravel also stores an explicit
     * null content (counting its arguments); Hack cannot tell a null
     * argument from an omitted one, so null starts a captured slot.
     */
    public function slot(
        string $name,
        mixed $content = null,
        dict<string, mixed> $attributes = dict[],
    ): void {
        $current = $this->currentComponent();
        if ($content !== null) {
            $slots = $this->slots[$current] ?? dict[];
            $slots[$name] = $content;
            $this->slots[$current] = $slots;
        } else if (\ob_start()) {
            $slots = $this->slots[$current] ?? dict[];
            $slots[$name] = '';
            $this->slots[$current] = $slots;

            $stack = $this->slotStack[$current] ?? vec[];
            $stack[] = tuple($name, $attributes);
            $this->slotStack[$current] = $stack;
        }
    }

    // Save the slot content for rendering.
    public function endSlot(): void {
        $current = $this->currentComponent();
        $stack = $this->slotStack[$current] ?? vec[];
        list($currentName, $currentAttributes) = C\lastx($stack);
        $this->slotStack[$current] = Vec\take($stack, C\count($stack) - 1);

        $slots = $this->slots[$current] ?? dict[];
        $slots[$currentName] = new ComponentSlot(
            Str\trim(\ob_get_clean() as string),
            $currentAttributes,
        );
        $this->slots[$current] = $slots;
    }

    // Get the index for the current component.
    protected function currentComponent(): int {
        return C\count($this->componentStack) - 1;
    }

    // Flush all of the component state.
    protected function flushComponents(): void {
        $this->componentStack = vec[];
        $this->componentData = dict[];
        $this->currentComponentData = dict[];
        $this->slots = dict[];
        $this->slotStack = dict[];
    }
}
