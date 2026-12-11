namespace Illuminate\Filesystem;

use type Illuminate\Http\{Request, Response};
use type Illuminate\Support\Facades\{Storage, URL};

/**
 * Laravel's ReceiveFile: the controller for a served local disk's
 * temporary upload URLs, which writes a signed upload request's body to
 * the path and answers 204. Hack cannot call an object, so Laravel's
 * __invoke($request, $path) is invoke(), async because the disk is. A
 * path the disk rejects (Hacklar\StoragePathError, Flysystem's
 * PathTraversalDetected) is a 404.
 *
 * FilesystemServiceProvider registers no storage routes (see ServeFile),
 * so an application routes to this controller itself.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's controller is open to subclasses. */
class ReceiveFile {
    public function __construct(
        protected string $disk,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API: the disk's configuration, for subclasses. */
        protected dict<string, mixed> $config,
        protected bool $isProduction,
    ) {}

    // Handle the file upload request.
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
            await Storage::disk($this->disk)->put(
                $path,
                $request->getContent(),
            );
            return new Response('', 204);
        } catch (\Hacklar\StoragePathError $_) {
            throw new \Hacklar\HttpError(404, 'Not Found');
        }
    }

    // Determine if the request has a valid signature.
    protected function hasValidSignature(Request $request): bool {
        return \filter_var(
            $request->query('upload', false),
            \FILTER_VALIDATE_BOOLEAN,
        ) ===
            true &&
            $request->hasValidRelativeSignature(URL::getFacadeRoot());
    }
}
