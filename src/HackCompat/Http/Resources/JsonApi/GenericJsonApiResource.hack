namespace HackCompat\Http\Resources\JsonApi;

// Laravel's `new JsonApiResource($value)`: a JSON:API resource for a value
// with no resource class of its own, whose type comes from its model.
// JsonApiResource is abstract here because it declares the TResource type
// constant, which a concrete class would fix for its subclasses.
final class GenericJsonApiResource
    extends \Illuminate\Http\Resources\JsonApi\JsonApiResource {}
