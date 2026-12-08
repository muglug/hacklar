namespace Illuminate\View\Concerns;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Support\Str as Strings;
use type Illuminate\Contracts\View\{
    View as ViewContract,
    ViewCallback,
    ViewNames,
};

/**
 * Laravel's ManagesEvents: view creators and composers.
 *
 * Laravel registers them on the event dispatcher under "creating: {view}"
 * and "composing: {view}" names. The Hack dispatcher is typed to one event
 * class and its listeners are async, which would make make() async, so
 * the factory keeps the listeners itself under the same names: exact
 * names first, then wildcard names matched with Str::is, and a listener
 * returning false stops the rest, as Laravel's dispatcher does.
 * Laravel also takes "Class@method" composer strings that the container
 * resolves; Hack cannot call a method by name, so composers and creators
 * are callbacks, and composers() takes (views, callback) pairs.
 */
trait ManagesEvents {
    // The view event listeners, by event name.
    protected dict<string, vec<ViewCallback>> $viewListeners = dict[];

    abstract protected function normalizeName(string $name): string;

    // Register a view creator event.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function creator(
        ViewNames $views,
        ViewCallback $callback,
    ): vec<ViewCallback> {
        $creators = vec[];

        foreach (self::viewNameList($views) as $view) {
            $creators[] = $this->addViewEvent($view, $callback, 'creating: ');
        }

        return $creators;
    }

    // Register multiple view composers via an array.
    public function composers(
        vec<(ViewNames, ViewCallback)> $composers,
    ): vec<ViewCallback> {
        $registered = vec[];

        foreach ($composers as list($views, $callback)) {
            $registered =
                Vec\concat($registered, $this->composer($views, $callback));
        }

        return $registered;
    }

    // Register a view composer event.
    public function composer(
        ViewNames $views,
        ViewCallback $callback,
    ): vec<ViewCallback> {
        $composers = vec[];

        foreach (self::viewNameList($views) as $view) {
            $composers[] = $this->addViewEvent($view, $callback);
        }

        return $composers;
    }

    private static function viewNameList(ViewNames $views): vec<string> {
        return $views is string ? vec[$views] : $views;
    }

    // Add an event for a given view.
    protected function addViewEvent(
        string $view,
        ViewCallback $callback,
        string $prefix = 'composing: ',
    ): ViewCallback {
        $view = $this->normalizeName($view);

        $this->addEventListener($prefix.$view, $callback);

        return $callback;
    }

    // Add a listener to the event dispatcher.
    protected function addEventListener(
        string $name,
        ViewCallback $callback,
    ): void {
        $listeners = $this->viewListeners[$name] ?? vec[];
        $listeners[] = $callback;
        $this->viewListeners[$name] = $listeners;
    }

    // Call the composer for a given view.
    public function callComposer(ViewContract $view): void {
        $this->dispatchViewEvent('composing: '.$view->name(), $view);
    }

    // Call the creator for a given view.
    public function callCreator(ViewContract $view): void {
        $this->dispatchViewEvent('creating: '.$view->name(), $view);
    }

    // The listeners for an event: exact ones, then matching wildcards.
    protected function getViewListeners(string $event): vec<ViewCallback> {
        $listeners = $this->viewListeners[$event] ?? vec[];
        foreach ($this->viewListeners as $name => $wildcard) {
            if (Str\contains($name, '*') && Strings::is($name, $event))
                $listeners = Vec\concat($listeners, $wildcard);
        }
        return $listeners;
    }

    private function dispatchViewEvent(
        string $event,
        ViewContract $view,
    ): void {
        foreach ($this->getViewListeners($event) as $listener) {
            if ($listener($view) === false) break;
        }
    }

    // Determine if a view event has listeners.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function hasViewListeners(string $event): bool {
        return !C\is_empty($this->getViewListeners($event));
    }
}
