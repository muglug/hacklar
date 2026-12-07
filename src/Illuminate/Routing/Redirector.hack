namespace Illuminate\Routing;

use namespace HH\Lib\{Dict, Str};
use type Illuminate\Http\{Request, Response};

final class Redirector {
    const string INTENDED = 'url.intended';
    const string LEGACY_INTENDED = 'auth.intended';

    public function __construct(private Request $request) {}

    public function back(
        int $status = 302,
        dict<string, string> $headers = dict[],
        ?string $fallback = null,
    ): Response {
        return $this->createRedirect(
            UrlGenerator::previous($this->request, $fallback),
            $status,
            $headers,
        );
    }

    public function guest(
        string $path,
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): Response {
        $response = $this->to($path, $status, $headers);
        $request = $this->request;
        $intended = $request->method === 'GET' &&
            $request->route() is nonnull &&
            !$request->expectsJson()
            ? UrlGenerator::localTarget($request, $request->fullUrl())
            : UrlGenerator::previous($request);
        if ($intended is nonnull) $this->setIntendedUrl($intended);
        return $response;
    }

    public function intended(
        string $default = '/',
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): Response {
        return $this->createRedirect(
            $this->pullIntendedUrl($default),
            $status,
            $headers,
        );
    }

    public function to(
        string $path,
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): Response {
        $destination = UrlGenerator::localTarget($this->request, $path);
        invariant(
            $destination is nonnull,
            'Redirect destination must be local',
        );
        return $this->createRedirect($destination, $status, $headers);
    }

    protected function createRedirect(
        string $path,
        int $status,
        dict<string, string> $headers,
    ): Response {
        $headers = Dict\filter_keys(
            $headers,
            $key ==> Str\lowercase($key) !== 'location',
        );
        $headers['Location'] = $path;
        return new Response($status, '', $headers);
    }

    public function getIntendedUrl(): ?string {
        $session = $this->request->session;
        if ($session is null) return null;
        $key = $session->exists(self::INTENDED)
            ? self::INTENDED
            : self::LEGACY_INTENDED;
        $url = $session->get($key);
        return $url is string
            ? UrlGenerator::localTarget($this->request, $url)
            : null;
    }

    public function setIntendedUrl(string $url): this {
        $destination = UrlGenerator::localTarget($this->request, $url);
        invariant($destination is nonnull, 'Intended URL must be local');
        $session = $this->request->session;
        $session?->put(self::INTENDED, $destination);
        $session?->forget(self::LEGACY_INTENDED);
        return $this;
    }

    public function pullIntendedUrl(string $fallback): string {
        $destination = $this->getIntendedUrl();
        $this->request
            ->session
            ?->forget(vec[self::INTENDED, self::LEGACY_INTENDED]);
        return $destination ??
            UrlGenerator::localTarget($this->request, $fallback) ??
            '/';
    }
}
