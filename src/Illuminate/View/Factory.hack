namespace Illuminate\View;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Contracts\Container\Container;
use type Illuminate\Contracts\View\{
    Factory as FactoryContract,
    SharedData,
    ViewData,
    ViewHints,
};
use type Illuminate\View\Engines\{EngineFactory, EngineResolver};

/**
 * Laravel's view factory. Hack differences:
 * - Views are found by name in HackCompat\View\ViewRegistry (callbacks
 *   and XHP), which falls back to a FileViewFinder for static files. The
 *   default extensions map the registry's ".callback" and ".xhp"
 *   pseudo-paths to the "callback" and "xhp" engines, then css and html
 *   to the file engine; Laravel's "blade.php" and "php" entries are gone.
 * - There is no event dispatcher argument: view creators and composers
 *   are kept by the factory (see Concerns\ManagesEvents), so
 *   getDispatcher()/setDispatcher() are not ported.
 * - renderWhen(), renderUnless() and renderEach() are async, as views
 *   render asynchronously.
 * - share('__env', $this) is kept, so views can reach the factory from
 *   their data. Macros are not ported.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's createFactory() may return a subclass. */
class Factory implements FactoryContract {
    use Concerns\ManagesComponents;
    use Concerns\ManagesEvents;
    use Concerns\ManagesFragments;
    use Concerns\ManagesLayouts;
    use Concerns\ManagesLoops;
    use Concerns\ManagesStacks;
    use Concerns\ManagesTranslations;

    // The IoC container instance.
    protected ?Container $container = null;

    // Data that should be available to all templates.
    protected dict<string, mixed> $shared = dict[];

    // The extension to engine bindings.
    protected dict<string, string> $extensions = dict[
        'callback' => 'callback',
        'xhp' => 'xhp',
        'css' => 'file',
        'html' => 'file',
    ];

    // The "once" block IDs that have been rendered.
    protected dict<string, bool> $renderedOnce = dict[];

    // The cached array of engines for paths.
    protected dict<string, string> $pathEngineCache = dict[];

    // The cache of normalized names for views.
    protected dict<string, string> $normalizedNameCache = dict[];

    // Create a new view factory instance.
    public function __construct(
        protected EngineResolver $engines,
        protected ViewFinderInterface $finder,
    ) {
        $this->share('__env', $this);
    }

    // Get the evaluated view contents for the given view.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function file(
        string $path,
        ViewData $data = dict[],
        dict<string, mixed> $mergeData = dict[],
    ): View {
        $data = Dict\merge($mergeData, $this->parseData($data));

        $view = $this->viewInstance($path, $path, $data);
        $this->callCreator($view);
        return $view;
    }

    // Get the evaluated view contents for the given view.
    public function make(
        string $view,
        ViewData $data = dict[],
        dict<string, mixed> $mergeData = dict[],
    ): View {
        $view = $this->normalizeName($view);
        $path = $this->finder->find($view);

        // Next, we will create the view instance and call the view creator for the view
        // which can set any data, etc. Then we will return the view instance back to
        // the caller for rendering or performing other view manipulations on this.
        $data = Dict\merge($mergeData, $this->parseData($data));

        $instance = $this->viewInstance($view, $path, $data);
        $this->callCreator($instance);
        return $instance;
    }

    // Get the first view that actually exists from the given list.
    public function first(
        vec<string> $views,
        ViewData $data = dict[],
        dict<string, mixed> $mergeData = dict[],
    ): View {
        $view = C\find($views, $view ==> $this->exists($view));

        if ($view is null) {
            throw new \InvalidArgumentException(
                'None of the views in the given array exist.',
            );
        }

        return $this->make($view, $data, $mergeData);
    }

    // Get the rendered content of the view based on a given condition.
    public async function renderWhen(
        bool $condition,
        string $view,
        ViewData $data = dict[],
        dict<string, mixed> $mergeData = dict[],
    ): Awaitable<string> {
        if (!$condition) {
            return '';
        }

        return await $this->make($view, $this->parseData($data), $mergeData)
            ->render();
    }

    // Get the rendered content of the view based on the negation of a
    // given condition.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function renderUnless(
        bool $condition,
        string $view,
        ViewData $data = dict[],
        dict<string, mixed> $mergeData = dict[],
    ): Awaitable<string> {
        return $this->renderWhen(!$condition, $view, $data, $mergeData);
    }

    // Get the rendered contents of a partial from a loop.
    public async function renderEach(
        string $view,
        KeyedContainer<arraykey, mixed> $data,
        string $iterator,
        string $empty = 'raw|',
    ): Awaitable<string> {
        $result = '';

        // If is actually data in the array, we will loop through the data and append
        // an instance of the partial view to the final result HTML passing in the
        // iterated value of this data array, allowing the views to access them.
        if (C\count($data) > 0) {
            foreach ($data as $key => $value) {
                $result .= await $this
                    ->make($view, dict['key' => $key, $iterator => $value])
                    ->render();
            }
        }

        // If there is no data in the array, we will render the contents of the empty
        // view. Alternatively, the "empty view" could be a raw string that begins
        // with "raw|" for convenience and to let this know that it is a string.
        else {
            if (Str\starts_with($empty, 'raw|')) {
                $result = Str\slice($empty, 4);
            } else {
                $result = await $this->make($empty)->render();
            }
        }

        return $result;
    }

    // Normalize a view name.
    protected function normalizeName(string $name): string {
        $normalized = $this->normalizedNameCache[$name] ?? null;
        if ($normalized is null) {
            $normalized = ViewName::normalize($name);
            $this->normalizedNameCache[$name] = $normalized;
        }
        return $normalized;
    }

    // Parse the given data into a raw array.
    protected function parseData(ViewData $data): dict<string, mixed> {
        return $data is dict<_, _> ? $data : $data->toArray();
    }

    // Create a new view instance from the given arguments.
    protected function viewInstance(
        string $view,
        string $path,
        dict<string, mixed> $data,
    ): View {
        return new View(
            $this,
            $this->getEngineFromPath($path),
            $view,
            $path,
            $data,
        );
    }

    // Determine if a given view exists.
    public function exists(string $view): bool {
        try {
            $this->finder->find($view);
        } catch (\InvalidArgumentException $_) {
            return false;
        }

        return true;
    }

    // Get the appropriate view engine for the given path.
    public function getEngineFromPath(
        string $path,
    ): \Illuminate\Contracts\View\Engine {
        $engine = $this->pathEngineCache[$path] ?? null;
        if ($engine is nonnull) {
            return $this->engines->resolve($engine);
        }

        $extension = $this->getExtension($path);
        if ($extension is null) {
            throw new \InvalidArgumentException(
                'Unrecognized extension in file: '.$path.'.',
            );
        }

        $engine = $this->extensions[$extension];
        $this->pathEngineCache[$path] = $engine;
        return $this->engines->resolve($engine);
    }

    // Get the extension used by the view file.
    protected function getExtension(string $path): ?string {
        return C\find(
            Vec\keys($this->extensions),
            $value ==> Str\ends_with($path, '.'.$value),
        );
    }

    // Add a piece of shared data to the environment.
    public function share(SharedData $key, mixed $value = null): mixed {
        $keys = $key is string ? dict[$key => $value] : $key;

        foreach ($keys as $name => $item) {
            $this->shared[$name] = $item;
        }

        return $value;
    }

    // Increment the rendering counter.
    public function incrementRender(): void {
        $this->renderCount++;
    }

    // Decrement the rendering counter.
    public function decrementRender(): void {
        $this->renderCount--;
    }

    // Check if there are no active render operations.
    public function doneRendering(): bool {
        return $this->renderCount === 0;
    }

    // Determine if the given once token has been rendered.
    public function hasRenderedOnce(string $id): bool {
        return C\contains_key($this->renderedOnce, $id);
    }

    // Mark the given once token as having been rendered.
    public function markAsRenderedOnce(string $id): void {
        $this->renderedOnce[$id] = true;
    }

    // Add a location to the array of view locations.
    public function addLocation(string $location): void {
        $this->finder->addLocation($location);
    }

    // Prepend a location to the array of view locations.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function prependLocation(string $location): void {
        $this->finder->prependLocation($location);
    }

    // Add a new namespace to the loader.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function addNamespace(string $namespace, ViewHints $hints): this {
        $this->finder->addNamespace($namespace, $hints);

        return $this;
    }

    // Prepend a new namespace to the loader.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function prependNamespace(
        string $namespace,
        ViewHints $hints,
    ): this {
        $this->finder->prependNamespace($namespace, $hints);

        return $this;
    }

    // Replace the namespace hints for the given namespace.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function replaceNamespace(
        string $namespace,
        ViewHints $hints,
    ): this {
        $this->finder->replaceNamespace($namespace, $hints);

        return $this;
    }

    // Register a valid view extension and its engine.
    public function addExtension(
        string $extension,
        string $engine,
        ?EngineFactory $resolver = null,
    ): void {
        $this->finder->addExtension($extension);

        if ($resolver is nonnull) {
            $this->engines->register($engine, $resolver);
        }

        $extensions = dict[$extension => $engine];
        foreach ($this->extensions as $known => $knownEngine) {
            if ($known !== $extension) $extensions[$known] = $knownEngine;
        }
        $this->extensions = $extensions;

        $this->pathEngineCache = dict[];
    }

    // Flush all of the factory state like sections and stacks.
    public function flushState(): void {
        $this->renderCount = 0;
        $this->renderedOnce = dict[];

        $this->flushSections();
        $this->flushStacks();
        $this->flushComponents();
        $this->flushFragments();
    }

    // Flush all of the section contents if done rendering.
    public function flushStateIfDoneRendering(): void {
        if ($this->doneRendering()) {
            $this->flushState();
        }
    }

    // Get the extension to engine bindings.
    public function getExtensions(): dict<string, string> {
        return $this->extensions;
    }

    // Get the engine resolver instance.
    public function getEngineResolver(): EngineResolver {
        return $this->engines;
    }

    // Get the view finder instance.
    public function getFinder(): ViewFinderInterface {
        return $this->finder;
    }

    // Set the view finder instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setFinder(ViewFinderInterface $finder): void {
        $this->finder = $finder;
    }

    // Flush the cache of views located by the finder.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function flushFinderCache(): void {
        $this->getFinder()->flush();
    }

    // Get the IoC container instance.
    public function getContainer(): ?Container {
        return $this->container;
    }

    // Set the IoC container instance.
    public function setContainer(Container $container): void {
        $this->container = $container;
    }

    // Get an item from the shared data.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function shared(string $key, mixed $default = null): mixed {
        return \Illuminate\Support\Arr::get($this->shared, $key, $default);
    }

    // Get all of the shared data for the environment.
    public function getShared(): dict<string, mixed> {
        return $this->shared;
    }
}
