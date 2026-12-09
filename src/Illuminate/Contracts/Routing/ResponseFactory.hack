namespace Illuminate\Contracts\Routing;

use type Illuminate\Contracts\View\{ViewData, ViewNames};
use type Illuminate\Http\{
    JsonResponse,
    RedirectResponse,
    Response,
    StreamedEvent,
};

// eventStream()'s closing message: data sent as an "update" event, or a
// named event.
case type EventStreamEnd = string | StreamedEvent;

/**
 * Laravel's ResponseFactory contract. Rendering a view may wait on I/O, so
 * view() is async. Streamed bodies are produced by a callback returning
 * the chunks (Hack has no output buffer to capture echoes), and the
 * redirect methods take no $secure flag: the Redirector only redirects to
 * local paths, and Redirector::secure() builds an HTTPS one.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract; applications may bind their own factory. */
interface ResponseFactory {
    // Create a new response instance.
    public function make(
        mixed $content = '',
        int $status = 200,
        dict<string, string> $headers = dict[],
    ): Response;

    // Create a new "no content" response.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function noContent(
        int $status = 204,
        dict<string, string> $headers = dict[],
    ): Response;

    // Create a new response for a given view.
    public function view(
        ViewNames $view,
        ViewData $data = dict[],
        int $status = 200,
        dict<string, string> $headers = dict[],
    ): Awaitable<Response>;

    // Create a new JSON response instance.
    public function json(
        mixed $data = dict[],
        int $status = 200,
        dict<string, string> $headers = dict[],
        int $options = 0,
    ): JsonResponse;

    // Create a new JSONP response instance.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function jsonp(
        string $callback,
        mixed $data = dict[],
        int $status = 200,
        dict<string, string> $headers = dict[],
        int $options = 0,
    ): JsonResponse;

    // Create a new event stream response.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function eventStream(
        (function(): Traversable<mixed>) $callback,
        dict<string, string> $headers = dict[],
        ?EventStreamEnd $endStreamWith = '</stream>',
    ): Response;

    // Create a new streamed response instance.
    public function stream(
        (function(): Traversable<string>) $callback,
        int $status = 200,
        dict<string, string> $headers = dict[],
    ): Response;

    // Create a new streamed JSON response instance.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function streamJson(
        dict<string, mixed> $data,
        int $status = 200,
        dict<string, string> $headers = dict[],
        int $encodingOptions = 15,
    ): Response;

    // Create a new streamed response instance as a file download.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function streamDownload(
        (function(): Traversable<string>) $callback,
        ?string $name = null,
        dict<string, string> $headers = dict[],
        string $disposition = 'attachment',
    ): Response;

    // Create a new file download response.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function download(
        string $file,
        ?string $name = null,
        dict<string, string> $headers = dict[],
        string $disposition = 'attachment',
    ): Response;

    // Return the raw contents of a binary file.
    public function file(
        string $file,
        dict<string, string> $headers = dict[],
    ): Response;

    // Create a new redirect response to the given path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function redirectTo(
        string $path,
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse;

    // Create a new redirect response to a named route.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function redirectToRoute(
        string $route,
        dict<string, string> $parameters = dict[],
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse;

    // Create a new redirect response to a controller action.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function redirectToAction(
        UrlControllerAction $action,
        dict<string, string> $parameters = dict[],
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse;

    // Create a new redirect response, while putting the current URL in the
    // session.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function redirectGuest(
        string $path,
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse;

    // Create a new redirect response to the previously intended location.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function redirectToIntended(
        string $default = '/',
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse;
}
