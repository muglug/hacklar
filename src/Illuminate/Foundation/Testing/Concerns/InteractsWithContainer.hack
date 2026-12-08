namespace Illuminate\Foundation\Testing\Concerns;

/**
 * Laravel's container helpers for tests. The container takes typed keys,
 * so the binding is named by the type argument. mock(), partialMock() and
 * spy() need Mockery and are not ported; neither are the Vite, Mix and
 * defer fakes, which replace bindings this port does not make.
 */
trait InteractsWithContainer {
    require extends \HackCompat\Testing\TestCase;

    // Provided by InteractsWithTestCaseLifecycle.
    abstract public function app(): \Illuminate\Foundation\Application;

    // Register an instance of an object in the container.
    protected function swap<reify T as nonnull>(T $instance): T {
        return $this->instance<T>($instance);
    }

    // Register an instance of an object in the container.
    protected function instance<reify T as nonnull>(T $instance): T {
        $this->app()->instance<T>($instance);
        return $instance;
    }

    // Remove an instance registered with instance() or swap().
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function forgetMock<reify T as nonnull>(): this {
        $this->app()->container()->forgetInstance<T>();
        return $this;
    }
}
