# Application setup

## Configuring the application

Start application setup with `Application::configure($basePath)`. Register typed services, routes, and middleware on the builder and call `create()` to obtain the application. The optional second argument to `configure` supplies a custom exception `Handler`. It renders HTML for browser requests and JSON for API requests. In production, an unexpected exception produces a generic 500 and the logger records the error. Set `APP_DEBUG=true` locally to include the exception message. Register custom reporters with `reportUsing` and custom responses with `renderUsing`.

The public entry point uses `Application::handleRequest()` to handle the request, send the response, and drain deferred work through the bound HTTP kernel. Application code can bind a typed `Illuminate\Contracts\Http\Kernel` to customize that lifecycle.

## Service providers

Pass provider classes to `withProviders(vec[ExampleProvider::class])`. Providers register services in `register()` and can use those services in `boot()`. The first HTTP request runs the `RegisterProviders` and `BootProviders` stages. Attach callbacks to those classes with `beforeBootstrapping()` and `afterBootstrapping()`. Calling `boot()` directly also initializes the configured providers.

Packages can declare a typed `providers` list and can exclude another package from discovery with `dont_discover`. Pass exclusions to `Packages::providerManifest()` or `Packages::web()` to control discovery for one application. Framework providers register first, followed by discovered package providers and then application providers. A provider implementing `Illuminate\Contracts\Support\DeferrableProvider` advertises typed service keys through `provides()` and registers when a listed service is resolved.

The compiled provider manifest stays in memory by default. Call `withProviderManifestCache('storage/cache/providers.json')` to reuse a JSON manifest across application starts. Use an existing writable directory. Relative paths resolve against the application base path. Changing the configured provider list or its order rebuilds the cache. Delete the file when a deployment changes a provider's deferred services or event triggers.

Register a lazy provider with `withDeferredProvider(ExampleProvider::class, vec[ExampleService::class])`. The application or its container activates the provider on first resolution of an advertised service without an existing instance. When the application has already booted, the provider boots during that resolution. `loadDeferredProviders()` activates the providers explicitly.

A deferrable provider can override `when()` to list event classes or interfaces that activate it. HTTP and Artisan dispatch use their application context. For standalone dispatch, call the typed dispatcher inside `$app->runWithEvents($callback)`. Triggers run in registration order, and listeners installed during activation start receiving events on the next dispatch. Use `$app->registered($callback)` to run a callback after configured provider registration.

## Service container

Use `Illuminate\Container\Container::bind` to construct a fresh service on each resolution, `singleton` to share one, or `instance` to install a prebuilt implementation.

Register a service factory with `scoped<T>()` to share its resolved value until `forgetScopedInstances()` is called. `scopedIf<T>()` leaves an existing binding in place. A long-running application can call the reset at a lifecycle boundary to rebuild scoped services while retaining ordinary singletons.

Use `resolving<T>()` and `afterResolving<T>()` to observe freshly built services that match a type. Each callback receives the service and its container. `resolvingAny()` and `afterResolvingAny()` apply to all freshly built services and run before the typed callbacks in their respective phases.

Use `beforeResolving<T>()` to observe lookups for a specific typed key, including cached services. The callback receives the requested classname and the container, so it can supply a binding before lookup. `beforeResolvingAny()` runs for every key before the matching typed hooks.

Use `rebinding<T>()` to observe replacements for a typed key. It returns the current service when the key is bound. `refresh<T>()` accepts a typed assignment callable and invokes it on later replacements.

Use `$services->when<Report>()->needs<Storage>()->give($container ==> new ReportStorage())` to select a dependency while the `Report` factory is running. `giveService<ReportStorage>()` resolves that implementation through its own binding. Contextual selections run the dependency's decorators and resolution hooks. They bypass the default instance cache, and nested factories get their own context. Configure aliases before declaring contextual bindings that use them.

Use `extend<T>()` to decorate services before resolution callbacks run. A registered decorator applies to later factory builds. Extending an already cached service applies the new decorator immediately and notifies rebound listeners. `forgetExtenders<T>()` clears the decorators for future builds.

Use `alias<TTarget, TAlias>()` to expose a service through a supertype. Lookups share the target’s resolution, cache, decorators, and rebound listeners. An explicit binding or instance can replace the alias.

## Packages

Install reusable application packages in `App\packages()`. A package can register service bindings, routes, middleware, exception renderers, commands, jobs, scheduled tasks, migrations, seeders, and explicitly named resources. Package migrations and seeders have qualified names. The optional `check` callback validates configuration at registration. Packages can ship namespaced XHP components and expose individual `assets` with an explicit file and media type at `/vendor/<package>/<path>`. Service bindings from all packages are available before package routes register. The example account package supplies the account routes, queued mail handlers, and token commands.

[Back to the documentation index](README.md)
