namespace Illuminate\Http\Resources\Json;

use namespace HH\Lib\C;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Support\{Arrayable, Responsable};
use type Illuminate\Database\Eloquent\{JsonEncodingException, Model};
use type Illuminate\Http\{JsonResponse, Request};

/**
 * Laravel's JSON resource, which turns a value into the array a JSON
 * response carries.
 *
 * Hack differences:
 * - The wrapped value's type is the TResource type constant, so a
 *   resource reads it as the typed $this->resource instead of through
 *   __get and __call delegation:
 *
 *     final class UserResource extends JsonResource {
 *         const type TResource = Users;
 *         public function toArray(Request $request): dict<string, mixed> {
 *             return dict['id' => $this->resource->id];
 *         }
 *     }
 *
 *   JsonResource is abstract because it declares that constant; a
 *   subclass that leaves it out wraps mixed. TResource must be a type
 *   Hack can check at runtime (a class, mixed, or a container with
 *   wildcard type arguments), since make() checks values against it.
 * - make() takes one value, and collection() turns each item into a
 *   resource through make().
 * - toArray() may return an array, an Arrayable or a JsonSerializable, as
 *   in Laravel; resolve() returns a vec when every key is numeric and a
 *   dict otherwise, as PHP's array_values() would leave it.
 * - toAttributes() always uses toArray(): Laravel's $attributes property
 *   shortcut is not ported.
 * - When no request is given, the container's bound Request is used, or
 *   an empty GET request when none is bound.
 * - $preserveKeys is declared here, public, for the subclasses that set
 *   it, since Hack has no property_exists() check on a declared type.
 * - ResourceResponse reads the wrapper through wrapper() and
 *   forcesWrapping(), where Laravel reads get_class($resource)::$wrap.
 *   Hack warns when a subclass redeclares a static property, so a class
 *   that wraps differently from the others overrides these methods
 *   instead of redeclaring $wrap or $forceWrapping; wrap(),
 *   withoutWrapping() and the statics still set the default for every
 *   resource, as Laravel's do for classes that do not redeclare them.
 * - It is not ArrayAccess or UrlRoutable; see DelegatesToResource.
 */
<<__ConsistentConstruct>>
abstract class JsonResource implements \JsonSerializable, Responsable {
    use \Illuminate\Http\Resources\ConditionallyLoadsAttributes;
    use \Illuminate\Http\Resources\DelegatesToResource;

    <<__Enforceable>>
    abstract const type TResource = mixed;

    // The additional data that should be added to the top-level resource
    // array.
    public dict<arraykey, mixed> $with = dict[];

    // The additional metadata that should be added to the resource
    // response, set while the response is built.
    public dict<arraykey, mixed> $additional = dict[];

    // Indicates if the resource's collection keys should be preserved.
    public bool $preserveKeys = false;

    // The "data" wrapper that should be applied.
    public static ?string $wrap = 'data';

    // Whether to force wrapping even if the $wrap key exists in the
    // underlying resource data.
    public static bool $forceWrapping = false;

    public function __construct(public this::TResource $resource) {}

    // Create a new resource instance, checking the value against TResource.
    <<__NeedsConcrete>>
    public static function make(mixed $resource): this {
        return new static($resource as this::TResource);
    }

    // Create a new anonymous resource collection.
    <<__NeedsConcrete>>
    public static function collection(
        mixed $resource,
    ): AnonymousResourceCollection {
        $collection = static::newCollection($resource);
        $class = static::class;
        if (!C\contains_key(static::$cachedPreserveKeysAttributes, $class)) {
            static::$cachedPreserveKeysAttributes[$class] =
                (new \ReflectionClass($class))->getAttributeClass(
                    \Illuminate\Http\Resources\Attributes\PreserveKeys::class,
                ) is nonnull;
        }
        if (static::$cachedPreserveKeysAttributes[$class]) {
            $collection->preserveKeys = true;
        } else {
            $first = $collection->collection?->first();
            if ($first is JsonResource && $first->preserveKeys)
                $collection->preserveKeys = true;
        }
        return $collection;
    }

    // Create a new resource collection instance.
    <<__NeedsConcrete>>
    protected static function newCollection(
        mixed $resource,
    ): AnonymousResourceCollection {
        return new AnonymousResourceCollection($resource, static::class);
    }

    // Resolve the resource to an array.
    public function resolve(
        ?Request $request = null,
    ): KeyedContainer<arraykey, mixed> {
        $data = $this->resolveResourceData(
            $request ?? $this->resolveRequestFromContainer(),
        );
        if ($data is Arrayable<_, _>) {
            $data = $data->toArray();
        } else if ($data is \JsonSerializable) {
            $data = $data->jsonSerialize();
        }
        if ($data is null) {
            $data = dict[];
        } else if (!($data is KeyedContainer<_, _>)) {
            $data = vec[$data];
        }
        return $this->filter($data);
    }

    // The resource's attributes.
    public function toAttributes(Request $request): mixed {
        return $this->toArray($request);
    }

    // Resolve the resource data to an array.
    public function resolveResourceData(Request $request): mixed {
        return $this->toAttributes($request);
    }

    // Transform the resource into an array, an Arrayable or a
    // JsonSerializable value.
    public function toArray(Request $_request): mixed {
        $resource = $this->resource;
        if ($resource is null) return dict[];
        if ($resource is KeyedContainer<_, _>) return $resource;
        if ($resource is Arrayable<_, _>) return $resource->toArray();
        if ($resource is \JsonSerializable) return $resource->jsonSerialize();
        throw new \LogicException(
            'Resource ['.nameof static.'] wraps a value with no array form.',
        );
    }

    // Convert the resource to JSON.
    public function toJson(int $options = 0): string {
        $error = null;
        $json = \json_encode_with_error(
            $this->jsonSerialize(),
            inout $error,
            $options,
        );
        if ($error is nonnull || !($json is string)) {
            $resource = $this->resource;
            throw JsonEncodingException::forResource(
                nameof static,
                \is_object($resource)
                    ? \get_class($resource)
                    : (string)\gettype($resource),
                $resource is Model<_, _, _, _> ? $resource->getKey() : null,
                $error is nonnull ? $error[1] : 'Malformed JSON',
            );
        }
        return $json;
    }

    // Convert the resource to pretty print formatted JSON.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function toPrettyJson(int $options = 0): string {
        return $this->toJson(\JSON_PRETTY_PRINT | $options);
    }

    // Get any additional data that should be returned with the resource
    // array.
    public function with(Request $_request): dict<arraykey, mixed> {
        return $this->with;
    }

    // Add additional metadata to the resource response.
    public function additional(dict<arraykey, mixed> $data): this {
        $this->additional = $data;
        return $this;
    }

    // Get the JSON serialization options that should be applied to the
    // resource response.
    public function jsonOptions(): int {
        return 0;
    }

    // Customize the response for a request.
    public function withResponse(
        Request $_request,
        JsonResponse $_response,
    ): void {}

    // The container's bound request, or an empty GET request.
    protected function resolveRequestFromContainer(): Request {
        $container = Container::getInstance();
        return $container->bound<Request>()
            ? $container->make<Request>()
            : new Request('GET', '/');
    }

    // Set the string that should wrap the outer-most resource array.
    public static function wrap(string $value): void {
        static::$wrap = $value;
    }

    // Disable wrapping of the outer-most resource array.
    public static function withoutWrapping(): void {
        static::$wrap = null;
    }

    // The wrapper of this resource's class: the $wrap default unless a
    // subclass overrides it.
    public function wrapper(): ?string {
        return static::$wrap;
    }

    // Whether this resource's class forces wrapping: the $forceWrapping
    // default unless a subclass overrides it.
    public function forcesWrapping(): bool {
        return static::$forceWrapping;
    }

    // Transform the resource into an HTTP response.
    public function response(?Request $request = null): JsonResponse {
        return
            $this->toResponse($request ?? $this->resolveRequestFromContainer());
    }

    // Create an HTTP response that represents the object.
    public function toResponse(Request $request): JsonResponse {
        return (new ResourceResponse($this))->toResponse($request);
    }

    // Prepare the resource for JSON serialization.
    public function jsonSerialize(): mixed {
        return $this->resolve($this->resolveRequestFromContainer());
    }

    // Flush the resource's global state.
    public static function flushState(): void {
        static::$wrap = 'data';
        static::$forceWrapping = false;
    }
}
