namespace Illuminate\Filesystem;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Support\Facades\{Storage, URL};

/**
 * Laravel's ServeFile: the controller for a served local disk's temporary
 * URLs, which answers a signed (or, for a public disk, any) GET with the
 * file. Hack cannot call an object, so Laravel's __invoke($request,
 * $path) is invoke(), async because the disk is. The disk must be a FilesystemAdapter, whose serve() builds the
 * response. A path the disk rejects (Hacklar\StoragePathError, Flysystem's
 * PathTraversalDetected) is a 404.
 *
 * FilesystemServiceProvider mounts served disks at a public path answered
 * by FilesystemManager::publicResponse() and registers no storage routes,
 * so an application routes to this controller itself.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's controller is open to subclasses. */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
class ServeFile {
    public function __construct(
        protected string $disk,
        protected dict<string, mixed> $config,
        protected bool $isProduction,
    ) {}

    // Handle the file serving request.
    public async function invoke(
        Request $request,
        string $path,
    ): Awaitable<Response> {
        if (!$this->hasValidSignature($request))
            throw new \Hacklar\HttpError(
                $this->isProduction ? 404 : 403,
                $this->isProduction ? 'Not Found' : 'Forbidden',
            );
        try {
            $disk = Storage::disk($this->disk);
            if (!await $disk->exists($path))
                throw new \Hacklar\HttpError(404, 'Not Found');
            invariant(
                $disk is FilesystemAdapter,
                'Served disks must be FilesystemAdapter instances',
            );
            $headers = dict[
                'Cache-Control' =>
                    'no-store, no-cache, must-revalidate, max-age=0',
                'Content-Security-Policy' =>
                    "default-src 'none'; style-src 'unsafe-inline'; sandbox",
            ];
            $response = await $disk->serve($request, $path, null, $headers);
            if (
                !C\any(
                    Vec\keys($response->headers),
                    $name ==>
                        Str\lowercase($name) === 'content-security-policy',
                )
            ) $response->headers = $headers;
            return $response;
        } catch (\Hacklar\StoragePathError $_) {
            throw new \Hacklar\HttpError(404, 'Not Found');
        }
    }

    // Determine if the request has a valid signature, if applicable.
    protected function hasValidSignature(Request $request): bool {
        return \filter_var(
            $request->query('upload', false),
            \FILTER_VALIDATE_BOOLEAN,
        ) !==
            true &&
            (
                ($this->config['visibility'] ?? 'private') === 'public' ||
                $request->hasValidRelativeSignature(URL::getFacadeRoot())
            );
    }
}
