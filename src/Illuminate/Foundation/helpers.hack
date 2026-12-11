use type Facebook\XHP\HTML\input;
use type Illuminate\Contracts\View\ViewData;

// What abort() throws: a status code for an HttpException, or a response
// for an HttpResponseException. Laravel also takes a Responsable; a case
// type cannot hold both a class and an interface a subclass might
// implement, so pass $responsable->toResponse($request) instead.
case type AbortCode = int | \Illuminate\Http\Response;

// What view() renders: an XHP tree, or Laravel's view name (or names, of
// which the first that exists is used).
case type ViewContent = \Facebook\XHP\Core\node | string | vec<string>;

/**
 * Laravel's Foundation helpers.php, where the helper has a typed meaning.
 *
 * view() renders straight to a response, so a route can return it:
 *
 *   Route::get('/', $request ==> view(<welcome name="Samantha" />));
 *   Route::get('/', $request ==> view('welcome', dict['name' => 'Samantha']));
 *
 * Hack differences: Laravel's view() returns the factory, or a View that
 * the router turns into a response later; a Hack route handler returns a
 * response, so view() renders at once through the response factory, as
 * Response::view() does, and takes the same status and headers. An XHP
 * tree carries its own data as typed attributes, so it takes no $data; for
 * the factory or an unrendered View, use View::make() or the View facade.
 *
 * A Hack function has one return type, so the helpers that Laravel calls
 * with or without arguments to get either a value or a service keep the
 * value form, and the service form is the facade: response('...') makes a
 * response, and response()->json() is Response::json(); redirect('/home')
 * redirects, and redirect()->route() is Redirect::route(). auth() returns
 * the guard rather than the manager, and session() returns the current
 * request's store rather than reading or writing keys (Session::get() and
 * Session::put() do that). The helpers that need the current request read
 * the request being handled.
 */

// Render an XHP tree, or a named view with its data, into a response.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
async function view(
    ViewContent $view,
    ViewData $data = dict[],
    int $status = 200,
    dict<string, string> $headers = dict[],
): Awaitable<\Illuminate\Http\Response> {
    if ($view is \Facebook\XHP\Core\node) {
        if (!($data is dict<_, _>) || $data !== dict[])
            throw new \InvalidArgumentException(
                'An XHP view takes its data as attributes, not as view data.',
            );
        return \Illuminate\Support\Facades\Response::make(
            await \HackCompat\View\Engines\XhpEngine::renderNode($view),
            $status,
            $headers,
        );
    }
    return await \Illuminate\Support\Facades\Response::view(
        $view,
        $data,
        $status,
        $headers,
    );
}

// Throw an HttpException with the given data; a response is thrown as an
// HttpResponseException.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function abort(
    AbortCode $code,
    string $message = '',
    dict<string, string> $headers = dict[],
): noreturn {
    if ($code is \Illuminate\Http\Response)
        throw new \Illuminate\Http\Exceptions\HttpResponseException($code);
    throw new \Hacklar\HttpError($code, $message, $headers);
}

// Throw an HttpException with the given data if the given condition is true.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function abort_if(
    bool $boolean,
    AbortCode $code,
    string $message = '',
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    dict<string, string> $headers = dict[],
): void {
    if ($boolean) abort($code, $message, $headers);
}

// Throw an HttpException with the given data unless the given condition is true.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function abort_unless(
    bool $boolean,
    AbortCode $code,
    string $message = '',
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    dict<string, string> $headers = dict[],
): void {
    if (!$boolean) abort($code, $message, $headers);
}

// Redirect to a local path, over HTTPS when $secure is true.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function redirect(
    string $to,
    int $status = 302,
    dict<string, string> $headers = dict[],
    ?bool $secure = null,
): \Illuminate\Http\RedirectResponse {
    return $secure === true
        ? \Illuminate\Support\Facades\Redirect::secure($to, $status, $headers)
        : \Illuminate\Support\Facades\Redirect::to($to, $status, $headers);
}

// Create a new redirect response to the previous location.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function back(
    int $status = 302,
    dict<string, string> $headers = dict[],
    ?string $fallback = null,
): \Illuminate\Http\RedirectResponse {
    return \Illuminate\Support\Facades\Redirect::back(
        $status,
        $headers,
        $fallback,
    );
}

// Return a new response from the application.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function response(
    mixed $content = '',
    int $status = 200,
    dict<string, string> $headers = dict[],
): \Illuminate\Http\Response {
    return
        \Illuminate\Support\Facades\Response::make($content, $status, $headers);
}

// Get the CSRF token value.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function csrf_token(): string {
    $request = \Illuminate\Pagination\PaginationState::request();
    if ($request is null)
        throw new \RuntimeException(
            'csrf_token() needs a request being handled.',
        );
    return $request->csrfToken ?? \Hacklar\FormToken::issue($request);
}

// Generate a CSRF token form field. Laravel returns the field as an
// HtmlString; views are XHP, so it is an <input> element.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function csrf_field(): \Facebook\XHP\HTML\input {
    return
        <input
            type="hidden"
            name="_token"
            value={csrf_token()}
            autocomplete="off"
        />;
}

// Get the available auth guard: the default, or the named one.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function auth(
    ?string $guard = null,
): \Illuminate\Contracts\Auth\Guard<
    \Illuminate\Contracts\Auth\Authenticatable,
> {
    return \Illuminate\Support\Facades\Auth::guard($guard);
}

// Get the current request's session store.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function session(): \Illuminate\Session\Store {
    $request = \Illuminate\Pagination\PaginationState::request();
    if ($request is null)
        throw new \RuntimeException('session() needs a request being handled.');
    return $request->session();
}

// Get the path to the application folder.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function app_path(string $path = ''): string {
    return \Illuminate\Support\Facades\App::path($path);
}

// Get the path to the base of the install.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function base_path(string $path = ''): string {
    return \Illuminate\Support\Facades\App::basePath($path);
}

// Get the configuration path.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function config_path(string $path = ''): string {
    return \Illuminate\Support\Facades\App::configPath($path);
}

// Get the database path.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function database_path(string $path = ''): string {
    return \Illuminate\Support\Facades\App::databasePath($path);
}

// Get the path to the language folder.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function lang_path(string $path = ''): string {
    return \Illuminate\Support\Facades\App::langPath($path);
}

// Get the path to the public folder.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function public_path(string $path = ''): string {
    return \Illuminate\Support\Facades\App::publicPath($path);
}

// Get the path to the resources folder.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function resource_path(string $path = ''): string {
    return \Illuminate\Support\Facades\App::resourcePath($path);
}

// Get the path to the storage folder.
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function storage_path(string $path = ''): string {
    return \Illuminate\Support\Facades\App::storagePath($path);
}
