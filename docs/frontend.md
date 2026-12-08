# Views and frontend

## XHP views

XHP is Hacklar's server-side view system. Write views and layouts as namespaced `xhp class` components extending `Facebook\XHP\Core\element`. Declare typed inputs with `attribute` and return a node from `renderAsync`. Use `View::page` with a `Head` for a complete page, `View::render` for a node response, and `XhpEngine::renderNode` for standalone HTML such as mail. XHP escapes dynamic text and attributes and validates the component tree. Construct a fresh node for each render. Package views are imported by Hack namespace and compiled into the HHVM repo with the application. The sign-in, recovery, email, error, and Inertia views use this path. [Sign-in component](../example/xhp/Login.hack)

Laravel's view factory is ported as `Illuminate\View\Factory`, registered by `ViewServiceProvider`. Blade is not ported, and HHVM's repo mode cannot include template files, so view names resolve through a typed registry. `HackCompat\View\ViewRegistry` is the bound `ViewFinderInterface`: register a name with `callback('emails.welcome', async ($data) ==> ...)` for a string renderer or `xhp('home', $data ==> <home-page ... />)` for an XHP node. `find()` returns `name.callback` or `name.xhp`, and the factory maps those extensions to the callback and XHP engines. Unregistered names fall back to a `FileViewFinder` over `resources/views`, which serves static `.html` and `.css` files through the file engine. `view()->make($name, $data)->render()` is async. Composers, creators, `share`, sections, stacks, fragments, loops, components and `ComponentAttributeBag` behave as in Laravel; composers and creators are synchronous callbacks keyed by view name, with `*` wildcards. Class components extend `Illuminate\View\Component` and return a view, string, `HtmlString` or XHP node from `render()`; public data comes from an overridable `variables()` method instead of reflection. `ShareErrorsFromSession` shares the session's `errors` bag with every view.

Use `Head::withAssets` with `ViteAssets` and a list of source entries to load scripts and styles in a standalone XHP page. Inertia uses the same resolver and supports an `asset_entries` option. `ViteAssets::url` resolves versioned images and fonts by source path. Production tags include imported styles, module preloads, and integrity attributes supplied by the build manifest. A CSP middleware can pass its request nonce when rendering tags. `VITE_DEV_ORIGIN` optionally points the example's asset tags at a separate development server. Its default uses paths on the current origin for Vite's proxy. For a standalone page that uses a separate dev origin, allow that origin in the page's CSP.

Use `Head` with `View::page` to render page titles, canonical URLs, social previews and JSON-LD.

Hacklar vendors the [XHP library from Hakana](https://github.com/slackhq/hakana/tree/df4bdbe08cd676387c27d943517800f8e09b99cb/third-party/xhp-lib), with its [MIT license](../third-party/xhp-lib/LICENSE). The local adaptations use HSL for async mapping and align a few imports, scalar checks, and reflection calls with the pinned HHVM release. [Upstream XHP library](https://github.com/hhvm/xhp-lib)

## Inertia and Vite

With Node 22.12 or later, run `npm ci` and `npm run build`. Start HHVM and open `/app` for the Inertia people directory. The adapter serves the initial HTML, shared props, partial reloads, version-change responses, and Vite's hashed assets. `npm run dev` starts Vite, recompiles Hack on changes, and runs the HTTP server and worker. Open `/app` on the Vite dev origin. For server-rendered pages, run `npm run build:ssr`, start `npm run ssr`, and set `INERTIA_SSR=1` on the HTTP server. The renderer binds to loopback. `INERTIA_SSR_PORT` and `INERTIA_SSR_URL` override the listener and the application's rendering endpoint. The adapter falls back to client hydration if the rendering service fails. Supply an XHP document factory as `InertiaOptions.root` to customize the shell. Per-page options include `ssr`, `encrypt_history`, and `preserve_big_integers`. Use `Inertia::flash`, `clearHistory`, and `preserveFragment` for visit state.

An `InertiaProp` resolves an asynchronous value when the visit requests it. It supports deferred groups, optional and always-loaded values, once-only keys, append/prepend/deep merges, scroll metadata, and per-prop error rescue. The directory uses a lazy prop so partial visits can skip the search query.

`Laravel\Inertia\Testing\InertiaPage` (from `inertia($path)` in `tests/support/FeatureTest.hack`) reads an initial XHP-rendered page or an Inertia JSON reply. Assert the component, status, nested props, flash values, and deferred groups. `prop<T>` also checks a value's Hack type. Use `reloadOnly`, `reloadExcept`, and `loadDeferred` to drive additional visits through the same test case.

## Pagination controls

Paginators render XHP controls; see [Typed queries](queries.md#pagination).

[Back to the documentation index](README.md)
