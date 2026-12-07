namespace Illuminate\Http;

use namespace HH\Lib\{C, Regex, Str};
use type Illuminate\Contracts\Support\MessageProvider;
use type Illuminate\Session\Store as SessionStore;
use type Illuminate\Support\{MessageBag, Uri, ViewErrorBag};

// The keys to flash: one key, or a dict of keys and values.
case type RedirectFlashData = string | dict<string, mixed>;

// What withErrors() accepts: a message provider (such as a MessageBag),
// or messages keyed by field, or a single message.
case type RedirectErrors = MessageProvider
    | dict<arraykey, mixed>
    | vec<mixed>
    | string;

// Laravel's RedirectResponse over Symfony's. Laravel's __call, which
// turns withFoo($value) into with('foo', $value), is not ported: call
// with('foo', $value).
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's RedirectResponse can be extended. */
class RedirectResponse extends Response {
    protected string $targetUrl = '';
    protected ?Request $request = null;
    protected ?SessionStore $session = null;

    // Symfony's constructor: the status must be a redirect status.
    public function __construct(
        string $url,
        int $status = 302,
        dict<string, string> $headers = dict[],
    ) {
        parent::__construct('', $status, $headers);
        $this->setTargetUrl($url);
        if (!$this->isRedirect()) {
            throw new \InvalidArgumentException(
                'The HTTP status code is not a redirect ("'.
                (string)$status.
                '" given).',
            );
        }
    }

    // Symfony's isRedirect, optionally for a given location.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Symfony's API. */
    public function isRedirect(?string $location = null): bool {
        return C\contains(vec[201, 301, 302, 303, 307, 308], $this->status) &&
            ($location is null || $location === $this->locationHeader());
    }

    private function locationHeader(): ?string {
        foreach ($this->headers as $name => $value) {
            if (Str\lowercase($name) === 'location') return $value;
        }
        return null;
    }

    public function getTargetUrl(): string {
        return $this->targetUrl;
    }

    // Symfony's setTargetUrl: the Location header and a page that
    // refreshes to the URL.
    public function setTargetUrl(string $url): this {
        if ($url === '') {
            throw new \InvalidArgumentException(
                'Cannot redirect to an empty URL.',
            );
        }
        $this->targetUrl = $url;
        $escaped = \htmlspecialchars($url, \ENT_QUOTES, 'UTF-8');
        $this->setContent(Str\format(
            '<!DOCTYPE html>
<html>
    <head>
        <meta charset="UTF-8" />
        <meta http-equiv="refresh" content="0;url=\'%s\'" />

        <title>Redirecting to %s</title>
    </head>
    <body>
        Redirecting to <a href="%s">%s</a>.
    </body>
</html>',
            $escaped,
            $escaped,
            $escaped,
            $escaped,
        ));
        $this->header('Location', $url);
        $this->header('Content-Type', 'text/html; charset=utf-8');
        return $this;
    }

    // Flashes a piece of data, or a dict of them, to the session.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function with(RedirectFlashData $key, mixed $value = null): this {
        $session = $this->requireSession();
        foreach ($key is string ? dict[$key => $value] : $key as $k => $v) {
            $session->flash($k, $v);
        }
        return $this;
    }

    // Flashes the given input, or the request's, without uploaded files.
    public function withInput(?dict<arraykey, mixed> $input = null): this {
        $source = $input;
        if ($source is null) {
            $request = $this->request;
            invariant(
                $request is nonnull,
                'Set the request before flashing its input',
            );
            $source = $request->all();
        }
        $this->requireSession()
            ->flashInput($this->removeFilesFromInput($source));
        return $this;
    }

    protected function removeFilesFromInput(
        dict<arraykey, mixed> $input,
    ): dict<arraykey, mixed> {
        $out = dict[];
        foreach ($input as $key => $value) {
            if ($value is UploadedFile) continue;
            if ($value is dict<_, _>) {
                $value = $this->removeFilesFromInput($value);
            } else if ($value is vec<_>) {
                $value = vec($this->removeFilesFromInput(dict($value)));
            }
            $out[$key] = $value;
        }
        return $out;
    }

    // Flashes only the given keys of the request's input.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function onlyInput(arraykey ...$keys): this {
        return $this->withInput($this->requireRequest()->only(vec($keys)));
    }

    // Flashes the request's input except the given keys.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function exceptInput(arraykey ...$keys): this {
        return $this->withInput($this->requireRequest()->except(vec($keys)));
    }

    // Flashes a container of errors to the session under the bag key.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function withErrors(
        RedirectErrors $provider,
        string $key = 'default',
    ): this {
        $value = $this->parseErrors($provider);
        $session = $this->requireSession();
        $errors = $session->get('errors');
        if (!($errors is ViewErrorBag)) $errors = new ViewErrorBag();
        $session->flash('errors', $errors->put($key, $value));
        return $this;
    }

    protected function parseErrors(
        RedirectErrors $provider,
    ): \Illuminate\Contracts\Support\MessageBag {
        if ($provider is MessageProvider) return $provider->getMessageBag();
        if ($provider is string) return new MessageBag(dict[0 => $provider]);
        return new MessageBag(dict($provider));
    }

    // Adds a fragment identifier to the URL, replacing any existing one.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function withFragment(string $fragment): this {
        $hash = Str\search($fragment, '#');
        $fragment = $hash is null ? $fragment : Str\slice($fragment, $hash + 1);
        return $this->withoutFragment()
            ->setTargetUrl($this->getTargetUrl().'#'.$fragment);
    }

    public function withoutFragment(): this {
        $url = $this->getTargetUrl();
        $hash = Str\search($url, '#');
        return $this->setTargetUrl(
            $hash is null ? $url : Str\slice($url, 0, $hash),
        );
    }

    // Redirects to the fallback unless the target has the request's host,
    // and optionally its scheme and port. Targets a browser may resolve to
    // another host (backslashes, controls, whitespace) fall back too.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function enforceSameOrigin(
        string $fallback,
        bool $validateScheme = true,
        bool $validatePort = true,
    ): this {
        if (Regex\matches($this->targetUrl, re'/[\\\\\x00-\x20\x7F]/')) {
            return $this->setTargetUrl($fallback);
        }
        try {
            $target = Uri::of($this->targetUrl);
        } catch (\InvalidArgumentException $_) {
            return $this->setTargetUrl($fallback);
        }
        $current = Uri::of($this->requireRequest()->schemeAndHttpHost());
        if (
            $target->host() !== $current->host() ||
            ($validateScheme && $target->scheme() !== $current->scheme()) ||
            ($validatePort && $target->port() !== $current->port())
        ) {
            $this->setTargetUrl($fallback);
        }
        return $this;
    }

    <<__Override>>
    public function getOriginalContent(): mixed {
        return null;
    }

    public function getRequest(): ?Request {
        return $this->request;
    }

    public function setRequest(Request $request): this {
        $this->request = $request;
        return $this;
    }

    public function getSession(): ?SessionStore {
        return $this->session;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent, as in Laravel. */
    public function setSession(SessionStore $session): this {
        $this->session = $session;
        return $this;
    }

    // Laravel's Responsable::toResponse: the redirect itself.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function toResponse(mixed $_request): this {
        return $this;
    }

    private function requireSession(): SessionStore {
        $session = $this->session;
        invariant($session is nonnull, 'Set a session on the redirect first');
        return $session;
    }

    private function requireRequest(): Request {
        $request = $this->request;
        invariant($request is nonnull, 'Set a request on the redirect first');
        return $request;
    }
}
