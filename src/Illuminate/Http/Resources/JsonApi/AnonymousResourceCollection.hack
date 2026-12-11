namespace Illuminate\Http\Resources\JsonApi;

use namespace HH\Lib\{C, Dict, Vec};
use type Illuminate\Database\Eloquent\Model;
use type Illuminate\Http\{JsonResponse, Request};
use type Illuminate\Http\Resources\Json\AnonymousResourceCollection as BaseAnonymousResourceCollection
;
use type Illuminate\Support\Collection;

// The collection JsonApiResource::collection() builds: a list of resource
// objects, with the included resources of all of them.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's anonymous collections can be extended. */
class AnonymousResourceCollection extends BaseAnonymousResourceCollection {
    use Concerns\ResolvesJsonApiRequest;

    <<__Override>>
    public function with(Request $request): dict<arraykey, mixed> {
        $jsonApiRequest = $this->resolveJsonApiRequestFrom($request);
        $included = vec[];
        foreach ($this->resources() as $resource) {
            foreach (
                $resource->resolveIncludedResourceObjects($jsonApiRequest)
                    ->all() as $object
            )
                $included[] = $object;
        }
        $included = (new Collection($included))
            ->uniqueStrict(($object, $_) ==> $object['_uniqueKey'] ?? null)
            ->map(
                ($object, $_) ==>
                    Dict\filter_keys($object, $key ==> $key !== '_uniqueKey'),
            )
            ->values()
            ->all()
            |> vec($$);
        $with = dict[];
        if (!C\is_empty($included)) $with['included'] = $included;
        if (!C\is_empty(JsonApiResource::$jsonApiInformation))
            $with['jsonapi'] = JsonApiResource::$jsonApiInformation;
        return $with;
    }

    <<__Override>>
    public function toAttributes(Request $request): mixed {
        $this->loadMissingRequestedRelationships($request);
        return Vec\map(
            $this->collection?->all() ?? vec[],
            $resource ==> $resource is JsonApiResource
                ? $resource->resolveResourceData($request)
                : $resource,
        );
    }

    // Load the requested relationships of all the collected models at once.
    protected function loadMissingRequestedRelationships(
        Request $request,
    ): void {
        $resources = $this->resources();
        $first = C\first($resources);
        if ($first is null) return;
        $first->loadMissingRequestedRelationshipsOn(
            $this->resolveJsonApiRequestFrom($request),
            new Collection(
                Vec\filter(
                    Vec\map($resources, $resource ==> $resource->resource),
                    $model ==> $model is Model<_, _, _, _, _>,
                ),
            ),
        );
    }

    <<__Override>>
    public function withResponse(
        Request $request,
        JsonResponse $response,
    ): void {
        $response->header('Content-Type', 'application/vnd.api+json');
    }

    private function resources(): vec<JsonApiResource> {
        $resources = vec[];
        foreach ($this->collection?->all() ?? vec[] as $resource) {
            if ($resource is JsonApiResource) $resources[] = $resource;
        }
        return $resources;
    }
}
