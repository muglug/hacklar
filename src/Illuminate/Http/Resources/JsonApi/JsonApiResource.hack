namespace Illuminate\Http\Resources\JsonApi;

use namespace HH\Lib\{C, Str};
use type Illuminate\Http\{JsonResponse, Request};
use type Illuminate\Http\Resources\Json\JsonResource;

/**
 * Laravel's JSON:API resource: a resource object with an id, a type,
 * attributes, relationships, links and meta, and the included resources
 * of the relationships the request names.
 *
 * Hack differences:
 * - The wrapper is always "data": wrapper() and forcesWrapping() are
 *   overridden, since Hack warns when a subclass redeclares the static
 *   $wrap (see JsonResource).
 * - Laravel's $attributes and $relationships property shortcuts are not
 *   ported (Hack has no property_exists() on a declared type); override
 *   toAttributes() or toArray(), and toRelationships().
 * - It is abstract, as JsonResource is, because of the TResource type
 *   constant; a value with no resource class of its own is shown with
 *   HackCompat's GenericJsonApiResource, Laravel's
 *   `new JsonApiResource($value)`.
 * - The hooks take the plain request, as Laravel's signatures do; the
 *   JSON:API request wraps it (see JsonApiRequest), so toResponse() and
 *   resolveRequestFromContainer() need no JSON:API override.
 */
<<__ConsistentConstruct>>
abstract class JsonApiResource extends JsonResource {
    use Concerns\ResolvesJsonApiElements;
    use Concerns\ResolvesJsonApiRequest;

    // The top-level "jsonapi" member: version, ext, profile and meta.
    public static dict<string, mixed> $jsonApiInformation = dict[];

    // The resource's links.
    protected dict<string, mixed> $jsonApiLinks = dict[];

    // The resource's meta information.
    protected dict<string, mixed> $jsonApiMeta = dict[];

    // Set the top-level "jsonapi" member; empty parts are left out.
    public static function configure(
        ?string $version = null,
        vec<string> $ext = vec[],
        vec<string> $profile = vec[],
        dict<string, mixed> $meta = dict[],
    ): void {
        $information = dict[];
        if ($version is nonnull && $version !== '')
            $information['version'] = $version;
        if (!C\is_empty($ext)) $information['ext'] = $ext;
        if (!C\is_empty($profile)) $information['profile'] = $profile;
        if (!C\is_empty($meta)) $information['meta'] = $meta;
        static::$jsonApiInformation = $information;
    }

    // The resource object's id; null uses the model's key.
    public function toId(Request $request): ?arraykey {
        return null;
    }

    // The resource object's type; null derives it from the class or model.
    public function toType(Request $request): ?string {
        return null;
    }

    // The resource's relationships by name, each with the resource class
    // it is shown with or the callback that resolves it, or null.
    public function toRelationships(
        Request $request,
    ): KeyedContainer<string, ?RelationResolverValue> {
        return dict[];
    }

    // The resource's links.
    public function toLinks(Request $request): dict<string, mixed> {
        return $this->jsonApiLinks;
    }

    // The resource's meta information.
    public function toMeta(Request $request): dict<string, mixed> {
        return $this->jsonApiMeta;
    }

    <<__Override>>
    public function with(Request $request): dict<arraykey, mixed> {
        $with = dict[];
        $included = $this->resolveIncludedResourceObjects(
            $this->resolveJsonApiRequestFrom($request),
        )
            ->uniqueStrict(($included, $_) ==> $included['_uniqueKey'] ?? null)
            ->map(($included, $_) ==> self::withoutUniqueKey($included))
            ->values()
            ->all()
            |> vec($$);
        if (!C\is_empty($included)) $with['included'] = $included;
        if (!C\is_empty(static::$jsonApiInformation))
            $with['jsonapi'] = static::$jsonApiInformation;
        return $with;
    }

    // An included resource object without its de-duplication key.
    private static function withoutUniqueKey(
        dict<string, mixed> $included,
    ): dict<string, mixed> {
        unset($included['_uniqueKey']);
        return $included;
    }

    <<__Override>>
    public function resolve(
        ?Request $request = null,
    ): KeyedContainer<arraykey, mixed> {
        return dict[
            'data' => $this->resolveResourceData(
                $request ?? $this->resolveRequestFromContainer(),
            ),
        ];
    }

    <<__Override>>
    public function resolveResourceData(Request $request): mixed {
        return $this->resolveResourceObject(
            $this->resolveJsonApiRequestFrom($request),
        );
    }

    <<__Override>>
    public function withResponse(
        Request $request,
        JsonResponse $response,
    ): void {
        $response->header('Content-Type', 'application/vnd.api+json');
    }

    <<__Override, __NeedsConcrete>>
    protected static function newCollection(
        mixed $resource,
    ): AnonymousResourceCollection {
        return new AnonymousResourceCollection($resource, static::class);
    }

    <<__Override>>
    public static function wrap(string $value): void {
        throw new \BadMethodCallException(
            Str\format('Using %s() method is not allowed.', __METHOD__),
        );
    }

    <<__Override>>
    public static function withoutWrapping(): void {
        throw new \BadMethodCallException(
            Str\format('Using %s() method is not allowed.', __METHOD__),
        );
    }

    <<__Override>>
    public function wrapper(): ?string {
        return 'data';
    }

    <<__Override>>
    public function forcesWrapping(): bool {
        return false;
    }

    <<__Override>>
    public static function flushState(): void {
        parent::flushState();
        static::$jsonApiInformation = dict[];
        static::$maxRelationshipDepth = 5;
    }
}
