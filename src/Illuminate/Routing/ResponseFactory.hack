namespace Illuminate\Routing;

use namespace HH\Lib\{C, Dict, Regex, Str};
use type Illuminate\Contracts\Routing\{
    ResponseFactory as FactoryContract,
    UrlControllerAction,
};
use type Illuminate\Contracts\View\{
    Factory as ViewFactory,
    ViewData,
    ViewNames,
};
use type Illuminate\Http\{
    JsonResponse,
    RedirectResponse,
    Response,
    StreamedEvent,
};
use type Illuminate\Routing\Exceptions\StreamedResponseException;

/**
 * Laravel's ResponseFactory, the response() helper's target, over the
 * ported Response classes, the view factory and the redirector.
 *
 * Hack-forced differences:
 * - view() is async, as rendering a view may wait on I/O. A list of view
 *   names renders the first that exists, as Laravel's view->first() does
 *   (the view factory contract here has exists() and make()).
 * - Streamed bodies come from a callback returning the chunks; Hack has no
 *   output buffer to capture what a PHP callback echoes. stream() always
 *   adds "X-Accel-Buffering: no", as Laravel does for generator callbacks.
 * - eventStream() takes messages from a Traversable; Laravel's
 *   StreamedEvent is not ported, so each message is an "update" event.
 *   Errors are not reported and swallowed but propagate to the sender.
 * - streamJson() streams the top-level dict: Traversable values are
 *   written element by element as JSON lists, other values are encoded
 *   whole, as Symfony's StreamedJsonResponse does for generators.
 * - download() and file() use the Response file stream with a content type
 *   guessed from the extension; the fallback name drops non-ASCII
 *   characters, as voku's transliteration (Str::ascii) is not ported.
 * - The redirect methods take no $secure flag: the Redirector redirects to
 *   local paths only, and Redirector::secure() builds an HTTPS one.
 * - Macroable is runtime magic and is left out.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's factory may be extended. */
class ResponseFactory implements FactoryContract {
    public function __construct(
        protected ViewFactory $view,
        protected Redirector $redirector,
    ) {}

    // Create a new response instance.
    public function make(
        mixed $content = '',
        int $status = 200,
        dict<string, string> $headers = dict[],
    ): Response {
        return new Response($content, $status, $headers);
    }

    // Create a new "no content" response.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function noContent(
        int $status = 204,
        dict<string, string> $headers = dict[],
    ): Response {
        return $this->make('', $status, $headers);
    }

    // Create a new response for a given view.
    public async function view(
        ViewNames $view,
        ViewData $data = dict[],
        int $status = 200,
        dict<string, string> $headers = dict[],
    ): Awaitable<Response> {
        if ($view is vec<_>) {
            $name = C\find($view, $name ==> $this->view->exists($name));
            if ($name is null)
                throw new \InvalidArgumentException(
                    'None of the views in the given array exist.',
                );
            $view = $name;
        }
        $rendered = await $this->view->make($view, $data)->render();
        return $this->make($rendered, $status, $headers);
    }

    // Create a new JSON response instance.
    public function json(
        mixed $data = dict[],
        int $status = 200,
        dict<string, string> $headers = dict[],
        int $options = 0,
    ): JsonResponse {
        return new JsonResponse($data, $status, $headers, $options);
    }

    // Create a new JSONP response instance.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function jsonp(
        string $callback,
        mixed $data = dict[],
        int $status = 200,
        dict<string, string> $headers = dict[],
        int $options = 0,
    ): JsonResponse {
        return $this->json($data, $status, $headers, $options)
            ->setCallback($callback);
    }

    // Create a new Markdown response.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function markdown(
        string $content = '',
        int $status = 200,
        dict<string, string> $headers = dict[],
    ): Response {
        return $this->make(
            $content,
            $status,
            Dict\merge($headers, dict['Content-Type' => 'text/markdown']),
        );
    }

    // Create a new event stream response.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function eventStream(
        (function(): Traversable<mixed>) $callback,
        dict<string, string> $headers = dict[],
        ?\Illuminate\Contracts\Routing\EventStreamEnd $endStreamWith =
            '</stream>',
    ): Response {
        return $this->stream(
            () ==> self::events($callback, $endStreamWith),
            200,
            Dict\merge($headers, dict[
                'Content-Type' => 'text/event-stream',
                'Cache-Control' => 'no-cache',
                'X-Accel-Buffering' => 'no',
            ]),
        );
    }

    // The stream's events, then the closing event. An exception thrown
    // while streaming is reported, not sent to the client, and ends the
    // stream.
    private static function events(
        (function(): Traversable<mixed>) $callback,
        ?\Illuminate\Contracts\Routing\EventStreamEnd $endStreamWith,
    ): \Generator<int, string, void> {
        try {
            foreach ($callback() as $message) {
                if (\connection_aborted()) break;
                yield $message is StreamedEvent
                    ? self::event($message->event, $message->data)
                    : self::event('update', $message);
            }
            if ($endStreamWith is StreamedEvent)
                yield self::event($endStreamWith->event, $endStreamWith->data);
            else if (
                $endStreamWith is nonnull && Str\trim($endStreamWith) !== ''
            )
                yield self::event('update', $endStreamWith);
        } catch (\Throwable $e) {
            self::report($e);
        }
    }

    private static function event(string $event, mixed $message): string {
        $data = $message is string || $message is num
            ? (string)$message
            : self::encode($message, 0);
        return "event: ".
            $event.
            "\ndata: ".
            Regex\replace($data, re"/\r\n|\r|\n/", "\ndata: ").
            "\n\n";
    }

    // Laravel's report() helper; the handler takes a request, so a blank
    // one is passed.
    private static function report(\Throwable $e): void {
        $container = \Illuminate\Container\Container::getInstance();
        if ($container->bound<\Illuminate\Foundation\Exceptions\Handler>())
            $container->get<\Illuminate\Foundation\Exceptions\Handler>()
                ->report(\Illuminate\Http\Request::create('/'), $e);
    }

    // Create a new streamed response instance.
    public function stream(
        (function(): Traversable<string>) $callback,
        int $status = 200,
        dict<string, string> $headers = dict[],
    ): Response {
        $response = Response::stream(
            $headers['Content-Type'] ?? 'text/html; charset=UTF-8',
            $callback,
        );
        $response->headers = Dict\merge(
            $response->headers,
            $headers,
            dict['X-Accel-Buffering' => 'no'],
        );
        return $response->setStatusCode($status);
    }

    // Create a new streamed JSON response instance.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function streamJson(
        dict<string, mixed> $data,
        int $status = 200,
        dict<string, string> $headers = dict[],
        int $encodingOptions = JsonResponse::DEFAULT_ENCODING_OPTIONS,
    ): Response {
        return $this->stream(
            () ==> self::jsonChunks($data, $encodingOptions),
            $status,
            Dict\merge(dict['Content-Type' => 'application/json'], $headers),
        );
    }

    private static function jsonChunks(
        dict<string, mixed> $data,
        int $options,
    ): \Generator<int, string, void> {
        yield '{';
        $first = true;
        foreach ($data as $key => $value) {
            yield ($first ? '' : ',').self::encode($key, $options).':';
            $first = false;
            if (!($value is Traversable<_>) || $value is Container<_>) {
                yield self::encode($value, $options);
                continue;
            }
            yield '[';
            $index = 0;
            foreach ($value as $item) {
                yield ($index === 0 ? '' : ',').self::encode($item, $options);
                $index++;
            }
            yield ']';
        }
        yield '}';
    }

    private static function encode(mixed $value, int $options): string {
        $error = null;
        $encoded = \json_encode_with_error($value, inout $error, $options);
        if (!($encoded is string))
            throw new \InvalidArgumentException(
                $error is nonnull ? $error[1] : 'Malformed JSON',
            );
        return $encoded;
    }

    // Create a new streamed response instance as a file download.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function streamDownload(
        (function(): Traversable<string>) $callback,
        ?string $name = null,
        dict<string, string> $headers = dict[],
        string $disposition = 'attachment',
    ): Response {
        $response = $this->stream(
            () ==> self::withWrappedException($callback),
            200,
            $headers,
        );
        unset($response->headers['X-Accel-Buffering']);
        if ($name is nonnull)
            $response->headers['Content-Disposition'] = self::makeDisposition(
                $disposition,
                $name,
                $this->fallbackName($name),
            );
        return $response;
    }

    private static function withWrappedException(
        (function(): Traversable<string>) $callback,
    ): \Generator<int, string, void> {
        try {
            foreach ($callback() as $chunk)
                yield $chunk;
        } catch (\Throwable $e) {
            throw new StreamedResponseException($e);
        }
    }

    // Create a new file download response.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function download(
        string $file,
        ?string $name = null,
        dict<string, string> $headers = dict[],
        string $disposition = 'attachment',
    ): Response {
        $response = $this->file($file, $headers);
        $name ??= \basename($file);
        $response->headers['Content-Disposition'] = self::makeDisposition(
            $disposition,
            $name,
            $this->fallbackName($name),
        );
        return $response;
    }

    // Convert the string to ASCII characters that are equivalent to the
    // given name.
    protected function fallbackName(string $name): string {
        $fallback = Regex\replace($name, re'/[^\x20-\x7e]|%/', '');
        return $fallback !== ''
            ? $fallback
            : Str\repeat('_', (int)\mb_strlen($name));
    }

    // Return the raw contents of a binary file.
    public function file(
        string $file,
        dict<string, string> $headers = dict[],
    ): Response {
        $extension =
            Str\lowercase((string)\pathinfo($file, \PATHINFO_EXTENSION));
        $type = $headers['Content-Type'] ??
            (
                \HackCompat\Mime\MimeTypes::getDefault()
                    ->getMimeTypes($extension)[0] ??
                'application/octet-stream'
            );
        $response = Response::file($file, $type);
        $response->headers = Dict\merge($response->headers, $headers);
        return $response;
    }

    // Symfony's HeaderUtils::makeDisposition().
    private static function makeDisposition(
        string $disposition,
        string $filename,
        string $fallback,
    ): string {
        if ($disposition !== 'attachment' && $disposition !== 'inline')
            throw new \InvalidArgumentException(
                'The disposition must be either "attachment" or "inline".',
            );
        if (!Regex\matches($fallback, re'/^[\x20-\x7e]*$/'))
            throw new \InvalidArgumentException(
                'The filename fallback must only contain ASCII characters.',
            );
        if (Str\contains($fallback, '%'))
            throw new \InvalidArgumentException(
                'The filename fallback cannot contain the "%" character.',
            );
        if (
            Regex\matches($filename, re'#[/\\\\]#') ||
            Regex\matches($fallback, re'#[/\\\\]#')
        )
            throw new \InvalidArgumentException(
                'The filename and the fallback cannot contain the "/" and "\\" characters.',
            );
        $value = $disposition.'; filename='.self::quote($fallback);
        if ($filename !== $fallback)
            $value .= "; filename*=utf-8''".\rawurlencode($filename);
        return $value;
    }

    private static function quote(string $value): string {
        if (Regex\matches($value, re"/^[a-z0-9!#$%&'*.^_`|~-]+$/i"))
            return $value;
        return '"'.\addcslashes($value, '"\\').'"';
    }

    // Create a new redirect response to the given path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function redirectTo(
        string $path,
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        return $this->redirector->to($path, $status, $headers);
    }

    // Create a new redirect response to a named route.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function redirectToRoute(
        string $route,
        dict<string, string> $parameters = dict[],
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        return $this->redirector->route($route, $parameters, $status, $headers);
    }

    // Create a new redirect response to a controller action.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function redirectToAction(
        UrlControllerAction $action,
        dict<string, string> $parameters = dict[],
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        return
            $this->redirector->action($action, $parameters, $status, $headers);
    }

    // Create a new redirect response, while putting the current URL in the
    // session.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function redirectGuest(
        string $path,
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        return $this->redirector->guest($path, $status, $headers);
    }

    // Create a new redirect response to the previously intended location.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function redirectToIntended(
        string $default = '/',
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        return $this->redirector->intended($default, $status, $headers);
    }
}
