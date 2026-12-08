namespace Illuminate\Support\Facades;

use namespace HH\Lib\C;
use type HackCompat\Container\TypedBinding;
use type HackCompat\Support\ResolvedInstance;
use type Illuminate\Container\Container;
use type Illuminate\Support\Collection;
use type Illuminate\Support\Testing\Fakes\Fake;

/**
 * Laravel's facade base, without __callStatic.
 *
 * bin/facades generates one subclass per facade. Each subclass declares
 * typed static methods that forward to the service the container resolves,
 * copied from the service's public methods. Differences from Laravel:
 * - The accessor is the container key: a class or interface name, since
 *   the container is keyed by type rather than by strings like 'cache'.
 * - The application is the container (Application::container(), or the
 *   container an app builds by hand).
 * - getFacadeRoot(), swap() and resolved() are declared by each generated
 *   facade with its service type. This class holds the shared helpers they
 *   call, which take the service type as a reified type argument.
 * - A generic service (Dispatcher<mixed>) is resolved through its
 *   HackCompat\Container\TypedBinding subclass (EventBinding), since the
 *   container cannot check an erased type argument. bin/facades writes
 *   these next to the facades; the service's provider binds them.
 * - A fake that is not a subtype of the service (MailFake for MailManager)
 *   is kept beside the resolved instance; the generated methods the fake
 *   also has call the fake while it is active.
 * - spy(), partialMock(), shouldReceive() and expects() are left out: there
 *   is no Mockery. Swap in a test double or call the facade's fake().
 */
abstract class Facade {
    protected static ?Container $app = null;

    // Resolved services by accessor, each in a ResolvedInstance<T> so that
    // a generic service comes back with its type arguments.
    protected static dict<string, nonnull> $resolvedInstance = dict[];

    // Fakes that are not instances of the facade's service, by accessor,
    // boxed the same way.
    protected static dict<string, nonnull> $resolvedFake = dict[];

    // Laravel's $cached property. A facade that resolves a fresh instance
    // each time (Pipeline, Schema) overrides it.
    protected static function cached(): bool {
        return true;
    }

    public static function isFake(): bool {
        $name = static::getFacadeAccessor();
        if (C\contains_key(static::$resolvedFake, $name)) return true;
        $instance = static::$resolvedInstance[$name] ?? null;
        return $instance is ResolvedInstance<_> && $instance->value is Fake;
    }

    // Generated facades narrow the return type to their service.
    public static function getFacadeRoot(): nonnull {
        throw new \RuntimeException(
            'Facade does not implement getFacadeAccessor method.',
        );
    }

    protected static function getFacadeAccessor(): string {
        throw new \RuntimeException(
            'Facade does not implement getFacadeAccessor method.',
        );
    }

    // Laravel's resolveFacadeInstance($name); the service type names the
    // container entry.
    protected static function resolveFacadeInstance<
        <<__Enforceable>> reify T as nonnull,
    >(): T {
        $cached = static::cachedInstance<T>();
        if ($cached is nonnull) return $cached;
        $resolved = static::facadeApplication()->make<T>();
        if (static::cached())
            static::$resolvedInstance[static::getFacadeAccessor()] =
                new ResolvedInstance<T>($resolved);
        return $resolved;
    }

    // resolveFacadeInstance() for a generic service T, through the
    // TypedBinding subclass TBinding its provider binds.
    protected static function resolveGenericFacadeInstance<
        reify T as nonnull,
        <<__Enforceable>> reify TBinding as TypedBinding<T>,
    >(): T {
        $cached = static::cachedInstance<T>();
        if ($cached is nonnull) return $cached;
        $resolved = static::facadeApplication()->make<TBinding>()->value;
        if (static::cached())
            static::$resolvedInstance[static::getFacadeAccessor()] =
                /* HAKANA_IGNORE[PossiblyInvalidArgument] TBinding holds a T, which is nonnull. */
                new ResolvedInstance<T>($resolved);
        return $resolved;
    }

    protected static function cachedInstance<reify T as nonnull>(): ?T {
        $instance =
            static::$resolvedInstance[static::getFacadeAccessor()] ?? null;
        return $instance is null
            ? null
            : ($instance as ResolvedInstance<T>)->value;
    }

    // Laravel's swap($instance).
    protected static function swapInstance<reify T as nonnull>(
        T $instance,
    ): void {
        static::$resolvedInstance[static::getFacadeAccessor()] =
            new ResolvedInstance<T>($instance);
        static::$app?->instance<T>($instance);
    }

    protected static function swapGenericInstance<
        reify T as nonnull,
        reify TBinding as TypedBinding<T>,
    >(T $instance, TBinding $binding): void {
        static::$resolvedInstance[static::getFacadeAccessor()] =
            new ResolvedInstance<T>($instance);
        static::$app?->instance<T>($instance);
        static::$app?->instance<TBinding>($binding);
    }

    // Keeps a fake that is not an instance of the service, or that has
    // assertions the service lacks. The container keeps the service;
    // fake() binds the contracts the fake implements.
    protected static function swapFake<reify T as Fake>(T $fake): void {
        static::$resolvedFake[static::getFacadeAccessor()] =
            new ResolvedInstance<T>($fake);
    }

    // The active fake of type T, if fake() was called.
    protected static function resolvedFake<reify T as Fake>(): ?T {
        $fake = static::$resolvedFake[static::getFacadeAccessor()] ?? null;
        return $fake is ResolvedInstance<T> ? $fake->value : null;
    }

    // The active fake of type T, for its assertions.
    protected static function fakeInstance<reify T as Fake>(): T {
        $fake = static::resolvedFake<T>();
        if ($fake is null)
            throw new \RuntimeException(
                'The facade is not faked. Call its fake() method first.',
            );
        return $fake;
    }

    // Laravel's resolved($callback).
    protected static function whenResolved<
        <<__Enforceable>> reify T as nonnull,
    >((function(T, Container): void) $callback): void {
        $app = static::facadeApplication();
        if ($app->resolved<T>())
            $callback(static::resolveFacadeInstance<T>(), $app);
        $app->afterResolving<T>($callback);
    }

    protected static function whenGenericResolved<
        reify T as nonnull,
        <<__Enforceable>> reify TBinding as TypedBinding<T>,
    >((function(T, Container): void) $callback): void {
        $app = static::facadeApplication();
        if ($app->resolved<TBinding>())
            $callback(
                static::resolveGenericFacadeInstance<T, TBinding>(),
                $app,
            );
        $app->afterResolving<TBinding>(
            ($binding, $container) ==> $callback($binding->value, $container),
        );
    }

    public static function clearResolvedInstance(?string $name = null): void {
        $name ??= static::getFacadeAccessor();
        unset(static::$resolvedInstance[$name]);
        unset(static::$resolvedFake[$name]);
    }

    public static function clearResolvedInstances(): void {
        static::$resolvedInstance = dict[];
        static::$resolvedFake = dict[];
    }

    // Laravel's alias table. Blade, Concurrency, Date, Password, Response,
    // Validator and Vite have no facade here.
    public static function defaultAliases(): Collection<string, string> {
        return new Collection(dict[
            'App' => App::class,
            'Arr' => \Illuminate\Support\Arr::class,
            'Artisan' => Artisan::class,
            'Auth' => Auth::class,
            'Benchmark' => \Illuminate\Support\Benchmark::class,
            'Broadcast' => Broadcast::class,
            'Bus' => Bus::class,
            'Cache' => Cache::class,
            'Config' => Config::class,
            'Context' => Context::class,
            'Cookie' => Cookie::class,
            'Crypt' => Crypt::class,
            'DB' => DB::class,
            'Eloquent' => \Illuminate\Database\Eloquent\Model::class,
            'Event' => Event::class,
            'File' => File::class,
            'Gate' => Gate::class,
            'Hash' => Hash::class,
            'Http' => Http::class,
            'Image' => Image::class,
            'Js' => \Illuminate\Support\Js::class,
            'Lang' => Lang::class,
            'Log' => Log::class,
            'Mail' => Mail::class,
            'Notification' => Notification::class,
            'Number' => \Illuminate\Support\Number::class,
            'Process' => Process::class,
            'Queue' => Queue::class,
            'RateLimiter' => RateLimiter::class,
            'Redirect' => Redirect::class,
            'Request' => Request::class,
            'Route' => Route::class,
            'Schedule' => Schedule::class,
            'Schema' => Schema::class,
            'Session' => Session::class,
            'Storage' => Storage::class,
            'Str' => \Illuminate\Support\Str::class,
            'Uri' => \Illuminate\Support\Uri::class,
            'URL' => URL::class,
            'View' => View::class,
        ]);
    }

    public static function getFacadeApplication(): ?Container {
        return static::$app;
    }

    public static function setFacadeApplication(?Container $app): void {
        static::$app = $app;
    }

    protected static function facadeApplication(): Container {
        $app = static::$app;
        if ($app is null)
            throw new \RuntimeException('A facade root has not been set.');
        return $app;
    }
}
