namespace Illuminate\Foundation;

use namespace HH\Lib\{C, Str};
use type Illuminate\Support\HtmlString;

/**
 * Laravel's mix() helper as a class: the versioned URL of a Laravel Mix
 * asset. Laravel reads public_path() and the app.mix_url,
 * app.mix_hot_proxy_url and app.debug config; here the public path and
 * those settings are constructor arguments, and a missing manifest entry
 * outside debug mode goes to the given reporter (Laravel's report()).
 * Manifests are cached per path for the process, as Laravel's static
 * cache is.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class Mix {
    private static dict<string, dict<string, string>> $manifests = dict[];

    public function __construct(
        private string $publicPath,
        private string $mixUrl = '',
        private ?string $hotProxyUrl = null,
        private bool $debug = false,
        private ?(function(\Throwable): void) $report = null,
    ) {}

    // Get the path to a versioned Mix file. Laravel's __invoke: Hack
    // cannot call an object.
    public function invoke(
        string $path,
        string $manifestDirectory = '',
    ): HtmlString {
        if (!Str\starts_with($path, '/')) $path = '/'.$path;

        if (
            $manifestDirectory !== '' &&
            !Str\starts_with($manifestDirectory, '/')
        )
            $manifestDirectory = '/'.$manifestDirectory;

        $hot = $this->publicPath($manifestDirectory.'/hot');
        if (\is_file($hot)) {
            $url = Str\trim_right((string)\file_get_contents($hot));

            $customUrl = $this->hotProxyUrl;
            if ($customUrl is nonnull && $customUrl !== '')
                return new HtmlString($customUrl.$path);

            if (
                Str\starts_with($url, 'http://') ||
                Str\starts_with($url, 'https://')
            ) {
                $colon = Str\search($url, ':') ?? 0;
                return new HtmlString(Str\slice($url, $colon + 1).$path);
            }

            return new HtmlString('//localhost:8080'.$path);
        }

        $manifestPath =
            $this->publicPath($manifestDirectory.'/mix-manifest.json');

        if (!C\contains_key(self::$manifests, $manifestPath)) {
            if (!\is_file($manifestPath))
                throw new MixManifestNotFoundException(
                    'Mix manifest not found at: '.$manifestPath,
                );

            $decoded = \json_decode(
                (string)\file_get_contents($manifestPath),
                true,
                512,
                \JSON_FB_HACK_ARRAYS,
            );
            $manifest = dict[];
            if ($decoded is KeyedContainer<_, _>)
                foreach ($decoded as $key => $value)
                    if ($key is string && $value is string)
                        $manifest[$key] = $value;
            self::$manifests[$manifestPath] = $manifest;
        }

        $manifest = self::$manifests[$manifestPath];

        $file = $manifest[$path] ?? null;
        if ($file is null) {
            $exception = new MixFileNotFoundException(
                'Unable to locate Mix file: '.$path.'.',
            );

            if (!$this->debug) {
                $report = $this->report;
                if ($report is nonnull) $report($exception);

                return new HtmlString($path);
            }
            throw $exception;
        }

        return new HtmlString($this->mixUrl.$manifestDirectory.$file);
    }

    private function publicPath(string $path): string {
        return Str\trim_right($this->publicPath, '/').$path;
    }

    // Forget the cached manifests.
    private static function flushState(): void {
        self::$manifests = dict[];
    }
}
