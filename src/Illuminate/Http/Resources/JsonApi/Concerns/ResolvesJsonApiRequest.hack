namespace Illuminate\Http\Resources\JsonApi\Concerns;

use type Illuminate\Http\Request;
use type Illuminate\Http\Resources\JsonApi\JsonApiRequest;

// The JSON:API request for a request.
trait ResolvesJsonApiRequest {
    // Resolve the JSON:API request wrapping the given request.
    protected function resolveJsonApiRequestFrom(
        Request $request,
    ): JsonApiRequest {
        return JsonApiRequest::createFrom($request);
    }
}
