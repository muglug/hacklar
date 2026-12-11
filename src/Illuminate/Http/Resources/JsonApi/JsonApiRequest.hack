namespace Illuminate\Http\Resources\JsonApi;

use namespace HH\Lib\{C, Dict, Math, Str, Vec};
use type Illuminate\Http\Request;

/**
 * Laravel's JSON:API request: the request with its sparse fieldsets
 * (?fields[type]=a,b) and included relationships (?include=a,b.c).
 *
 * Laravel's JsonApiRequest extends Request and is made with createFrom().
 * Request is final here (see FormRequest for why), so a JSON:API request
 * wraps the request instead, and the request's methods are forwarded by
 * the generated ForwardsRequestCalls trait. Resources take the plain
 * request in their hooks (toId(), toAttributes() and the others), as
 * Laravel's signatures do, and wrap it where they read the query string.
 */
final class JsonApiRequest implements \HackCompat\Support\InteractsWithData {
    use \Illuminate\Support\Traits\InteractsWithData;
    use \Illuminate\Support\Traits\Conditionable;
    use \HackCompat\Foundation\Http\ForwardsRequestCalls;

    // The cached sparse fieldsets.
    protected ?dict<arraykey, vec<string>> $cachedSparseFields = null;

    // The cached included relationships, each with its nested paths.
    protected ?dict<string, vec<?string>> $cachedSparseIncluded = null;

    public function __construct(private Request $request) {}

    // Laravel's Request::createFrom() for a JSON:API request: it wraps a
    // copy of the given request.
    public static function createFrom(Request $from): JsonApiRequest {
        return new JsonApiRequest(Request::createFrom($from));
    }

    // The request this JSON:API request wraps.
    public function request(): Request {
        return $this->request;
    }

    // InteractsWithData reads the wrapped request's input.
    protected function data(
        ?arraykey $key = null,
        mixed $default = null,
    ): mixed {
        return $this->request->input($key, $default);
    }

    // Validate the request's input; ForwardsRequestCalls leaves validate()
    // out, since a form request declares its own.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function validate(
        dict<string, \Illuminate\Validation\RuleSet> $rules,
        dict<string, string> $messages = dict[],
        dict<string, string> $attributes = dict[],
    ): dict<arraykey, mixed> {
        return $this->request->validate($rules, $messages, $attributes);
    }

    // The sparse fieldset requested for the type.
    public function sparseFields(string $key): vec<string> {
        return $this->sparseFieldsets()[$key] ?? vec[];
    }

    // Whether a sparse fieldset was requested for the type.
    public function hasSparseFieldset(string $key): bool {
        return C\contains_key($this->sparseFieldsets(), $key);
    }

    private function sparseFieldsets(): dict<arraykey, vec<string>> {
        $cached = $this->cachedSparseFields;
        if ($cached is nonnull) return $cached;
        $fields = $this->request->input('fields');
        $cached = $fields is KeyedContainer<_, _>
            ? Dict\map(
                $fields,
                $fieldset ==> !($fieldset is string) || $fieldset === ''
                    ? vec[]
                    : Str\split($fieldset, ','),
            )
            : dict[];
        $this->cachedSparseFields = $cached;
        return $cached;
    }

    // The included relationships: the top-level names without a key, or
    // the nested paths requested under the relationship, cut to
    // JsonApiResource::$maxRelationshipDepth.
    public function sparseIncluded(?string $key = null): ?vec<string> {
        $included = $this->cachedSparseIncluded;
        if ($included is null) {
            $input = $this->request->input('include');
            $input = $input is string ? $input : '';
            $included = dict[];
            foreach ($input === '' ? vec[] : Str\split($input, ',') as $item) {
                $parts = Str\split($item, '.', 2);
                $included[$parts[0]] ??= vec[];
                $included[$parts[0]][] = $parts[1] ?? null;
            }
            $this->cachedSparseIncluded = $included;
        }
        if ($key is null) return Vec\keys($included);
        if (!C\contains_key($included, $key)) return vec[];
        $depth = Math\maxva(0, JsonApiResource::$maxRelationshipDepth - 1);
        $paths = vec[];
        foreach ($included[$key] as $item) {
            if ($item is null || $item === '') continue;
            $item = Str\join(Vec\take(Str\split($item, '.'), $depth), '.');
            if ($item !== '') $paths[] = $item;
        }
        return $paths;
    }
}
