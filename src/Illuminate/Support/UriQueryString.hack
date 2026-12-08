namespace Illuminate\Support;

use type HackCompat\Uri\QueryString;
use type Hacklar\DataPath;
use type Illuminate\Support\Traits\DataKeys;

/**
 * Laravel's Illuminate\Support\UriQueryString: a URI's query string with
 * InteractsWithData's typed accessors. League\Uri\QueryString::extract is
 * HackCompat\Uri\QueryString::extract, so nested lists are int-keyed
 * dicts and all values are strings.
 */
final class UriQueryString
    implements
        \Illuminate\Contracts\Support\Arrayable<arraykey, mixed>,
        \HackCompat\Support\InteractsWithData,
        \StringishObject {
    use \Illuminate\Support\Traits\InteractsWithData;

    // Create a new URI query string instance.
    public function __construct(private Uri $uri) {}

    // Retrieve all data from the instance.
    <<__Override>>
    public function all(
        ?DataKeys $keys = null,
        arraykey ...$more
    ): dict<arraykey, mixed> {
        $query = $this->toArray();
        return $keys is null || $keys === vec[] || $keys === ''
            ? $query
            : self::selectInputPaths($query, $keys, $more);
    }

    // Retrieve data from the instance.
    <<__Override>>
    protected function data(
        ?arraykey $key = null,
        mixed $default = null,
    ): mixed {
        return $this->get($key, $default);
    }

    // Get a query string parameter.
    public function get(?arraykey $key = null, mixed $default = null): mixed {
        $query = $this->toArray();
        return $key is null ? $query : DataPath::get($query, $key, $default);
    }

    // Get the URL decoded version of the query string.
    public function decode(): string {
        return \rawurldecode($this->value());
    }

    // Get the string representation of the query string.
    public function value(): string {
        return $this->__toString();
    }

    // Convert the query string into an array.
    public function toArray(): dict<arraykey, mixed> {
        return QueryString::extract($this->value());
    }

    // Get the string representation of the query string.
    public function __toString(): string {
        return $this->uri->getUri()->getQuery() ?? '';
    }

    // InteractsWithData's isBackedEnum, declared here rather than on the
    // trait, as a method added to that trait sends Hakana into a stack
    // overflow. Every Hack enum has a base type, so any enum's name
    // qualifies.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function isBackedEnum(mixed $enumClass): bool {
        return $enumClass is string && \enum_exists($enumClass);
    }
}
