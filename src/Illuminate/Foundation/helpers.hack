use type Illuminate\Contracts\View\ViewData;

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
