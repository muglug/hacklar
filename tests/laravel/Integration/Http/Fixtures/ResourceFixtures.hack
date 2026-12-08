namespace Hacklar\Test\Laravel\Integration\Http\Fixtures;

use namespace App\Models;
use type Illuminate\Contracts\Support\Arrayable;
use type Illuminate\Http\Request;
use type Illuminate\Http\JsonResponse;
use type Illuminate\Http\Resources\Attributes\{Collects, PreserveKeys};
use type Illuminate\Http\Resources\Json\{
    AnonymousResourceCollection,
    JsonResource,
    ResourceCollection,
};

/**
 * The resource fixtures of laravel/framework tests/Integration/Http/Fixtures.
 * Post is a plain arrayable value in place of the Eloquent fixture model,
 * since generated models fix their columns; the relation fixtures wrap the
 * RelPost and RelUser models of tests/fixtures/relations.
 */
type PostAttributes = shape(
    ?'id' => int,
    ?'title' => string,
    ?'abstract' => string,
    ?'reading_time' => float,
);

final class Post implements Arrayable<string, mixed> {
    public ?int $id;
    public ?string $title;
    public ?float $reading_time;

    public function __construct(private PostAttributes $attributes) {
        $this->id = $attributes['id'] ?? null;
        $this->title = $attributes['title'] ?? null;
        $this->reading_time = $attributes['reading_time'] ?? null;
    }

    public function toArray(): dict<string, mixed> {
        return Shapes::toDict($this->attributes);
    }
}

final class Person {
    public function __construct(public string $first_name, public int $age) {}
}

/* HAKANA_IGNORE[MissingFinalOrAbstract] Other fixtures extend it. */
class PostResource extends JsonResource {
    const type TResource = Post;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict[
            'id' => $this->resource->id,
            'title' => $this->resource->title,
            'custom' => true,
        ];
    }

    <<__Override>>
    public function withResponse(
        Request $_request,
        JsonResponse $response,
    ): void {
        $response->header('X-Resource', 'True');
    }
}

final class ReallyEmptyPostResource extends JsonResource {
    const type TResource = Post;
}

final class PostResourceWithoutWrap extends PostResource {
    <<__Override>>
    public function wrapper(): ?string {
        return null;
    }
}

final class PostResourceWithExtraData extends PostResource {
    <<__Override>>
    public function with(Request $_request): dict<arraykey, mixed> {
        return dict['foo' => 'bar'];
    }
}

final class PostResourceWithOptionalData extends JsonResource {
    const type TResource = Post;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict[
            'id' => $this->resource->id,
            'first' => $this->when(false, 'value'),
            'second' => $this->when(true, 'value'),
            'third' => $this->when(true, 'value'),
            'fourth' => $this->when(false, 'value', 'default'),
            'fifth' => $this->when(false, 'value', 'default'),
        ];
    }
}

final class PostResourceWithUnlessOptionalData extends JsonResource {
    const type TResource = Post;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict[
            'id' => $this->resource->id,
            'first' => $this->unless(false, 'value'),
            'second' => $this->unless(true, 'value'),
            'third' => $this->unless(true, 'value'),
            'fourth' => $this->unless(false, 'value', 'default'),
            'fifth' => $this->unless(false, 'value', 'default'),
        ];
    }
}

final class PostResourceWithOptionalAttributes extends JsonResource {
    const type TResource = Post;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict[
            'id' => $this->whenNotNull($this->resource->id),
            'title' => $this->whenNotNull($this->resource->title, 'no title'),
        ];
    }
}

final class PostResourceWithOptionalMerging extends JsonResource {
    const type TResource = Post;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict[
            'id' => $this->resource->id,
            0 => $this->mergeWhen(false, dict['first' => 'value']),
            1 => $this->mergeWhen(true, dict['second' => 'value']),
        ];
    }
}

final class PostResourceWithJsonOptions extends JsonResource {
    const type TResource = Post;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict[
            'id' => $this->resource->id,
            'title' => $this->resource->title,
            'reading_time' => $this->resource->reading_time,
        ];
    }

    <<__Override>>
    public function jsonOptions(): int {
        return \JSON_PRESERVE_ZERO_FRACTION;
    }
}

final class JsonSerializableResource implements \JsonSerializable {
    public function __construct(public PostResource $resource) {}

    public function jsonSerialize(): mixed {
        return dict['id' => $this->resource->resource->id];
    }
}

final class SerializablePostResource extends PostResource {
    <<__Override>>
    public function toArray(Request $_request): mixed {
        return new JsonSerializableResource($this);
    }
}

final class ObjectResource extends JsonResource {
    const type TResource = Person;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict[
            'name' => $this->resource->first_name,
            'age' => $this->resource->age,
        ];
    }
}

final class ArrayResource extends JsonResource {}

final class ResourceWithPreservedKeys extends JsonResource {
    public bool $preserveKeys = true;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return $this->resource;
    }
}

<<PreserveKeys>>
final class ResourceWithPreserveKeysAttribute extends JsonResource {}

final class PostCollectionResource extends ResourceCollection {
    public ?class<JsonResource> $collects = PostResource::class;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict['data' => $this->collection];
    }
}

<<Collects(PostResource::class)>>
final class PostCollectionResourceUsingAttribute extends ResourceCollection {}

final class EmptyPostCollectionResource extends ResourceCollection {
    public ?class<JsonResource> $collects = PostResource::class;
}

final class PostCollectionResourceWithPaginationInformation
    extends ResourceCollection {
    public ?class<JsonResource> $collects = PostResource::class;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict['data' => $this->collection];
    }

    <<__Override>>
    public function paginationInformation(
        Request $_request,
        dict<string, mixed> $paginated,
        dict<string, mixed> $_default,
    ): dict<string, mixed> {
        return dict[
            'current_page' => $paginated['current_page'] ?? null,
            'per_page' => $paginated['per_page'] ?? null,
            'total' => $paginated['total'] ?? null,
            'total_page' => $paginated['last_page'] ?? null,
        ];
    }
}

final class AnonymousResourceCollectionWithPaginationInformation
    extends AnonymousResourceCollection {
    <<__Override>>
    public function paginationInformation(
        Request $_request,
        dict<string, mixed> $paginated,
        dict<string, mixed> $_default,
    ): dict<string, mixed> {
        return dict[
            'current_page' => $paginated['current_page'] ?? null,
            'per_page' => $paginated['per_page'] ?? null,
            'total' => $paginated['total'] ?? null,
            'total_page' => $paginated['last_page'] ?? null,
        ];
    }
}

final class PostResourceWithAnonymousResourceCollectionWithPaginationInformation
    extends JsonResource {
    const type TResource = Post;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict[
            'id' => $this->resource->id,
            'title' => $this->resource->title,
            'custom' => true,
        ];
    }

    <<__Override>>
    protected static function newCollection(
        mixed $resource,
    ): AnonymousResourceCollection {
        return new AnonymousResourceCollectionWithPaginationInformation(
            $resource,
            static::class,
        );
    }
}

// Filters arbitrary data, as the anonymous classes using
// ConditionallyLoadsAttributes do.
final class FilteringResource extends JsonResource {
    public function work(vec<mixed> $data): KeyedContainer<arraykey, mixed> {
        return $this->filter($data);
    }

    public function mergeWhenFor(
        bool $condition,
        mixed $value,
        mixed ...$default
    ): mixed {
        return $this->mergeWhen($condition, $value, ...$default);
    }

    public function mergeUnlessFor(
        bool $condition,
        mixed $value,
        mixed ...$default
    ): mixed {
        return $this->mergeUnless($condition, $value, ...$default);
    }
}

final class AuthorResource extends JsonResource {
    const type TResource = Models\RelUser;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict['email' => $this->resource->email];
    }
}

final class RelPostResource extends JsonResource {
    const type TResource = Models\RelPost;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict[
            'id' => $this->resource->id,
            'title' => $this->resource->title,
        ];
    }
}

final class PostResourceWithOptionalRelationship extends JsonResource {
    const type TResource = Models\RelPost;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict[
            'id' => $this->resource->id,
            'author' => $this->whenLoaded(
                'user',
                $user ==> new AuthorResource($user as Models\RelUser),
            ),
            'author_name' => $this->whenLoaded(
                'user',
                $user ==> ($user as Models\RelUser)->email,
            ),
        ];
    }
}

final class PostResourceWithOptionalRelationshipUsingNamedParameters
    extends JsonResource {
    const type TResource = Models\RelPost;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict[
            'id' => $this->resource->id,
            'author' => $this->whenLoaded(
                'user',
                $user ==> new AuthorResource($user as Models\RelUser),
            ),
            'author_defaulting_to_null' => $this->whenLoaded(
                'user',
                $user ==> new AuthorResource($user as Models\RelUser),
                null,
            ),
            'author_name' => $this->whenLoaded(
                'user',
                $user ==> ($user as Models\RelUser)->email,
                'Anonymous',
            ),
        ];
    }
}

final class AuthorResourceWithOptionalRelationship extends JsonResource {
    const type TResource = Models\RelUser;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict[
            'email' => $this->resource->email,
            'posts_count' => $this->whenLoaded(
                'posts',
                $posts ==> (string)\HH\Lib\C\count($posts as vec<_>).' posts',
                'not loaded',
            ),
            'latest_post_title' => $this->whenLoaded(
                'posts',
                $posts ==> {
                    $first = \HH\Lib\C\first($posts as vec<_>);
                    return $first is Models\RelPost
                        ? $first->title
                        : 'no posts yet';
                },
                'not loaded',
            ),
        ];
    }
}

final class AuthorResourceWithOptionalRelationshipCounts extends JsonResource {
    const type TResource = Models\RelUser;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict[
            'id' => $this->resource->id,
            'posts' => $this->whenCounted('posts'),
            'contracts' => $this->whenCounted(
                'posts',
                $count ==> (string)($count as int).' posts',
                'None',
            ),
        ];
    }
}

final class AuthorResourceWithOptionalRelationshipExists extends JsonResource {
    const type TResource = Models\RelUser;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict[
            'id' => $this->resource->id,
            'has_posts' => $this->whenExistsLoaded('posts'),
            'has_posts_text' => $this->whenExistsLoaded(
                'posts',
                $exists ==> ($exists as bool) ? 'Yes' : 'No',
                'No',
            ),
        ];
    }
}

final class AuthorResourceWithOptionalRelationshipAggregates
    extends JsonResource {
    const type TResource = Models\RelUser;

    <<__Override>>
    public function toArray(Request $_request): mixed {
        return dict[
            'id' => $this->resource->id,
            'latest_post' => $this->whenAggregated('posts', 'id', 'max'),
            'latest_post_text' => $this->whenAggregated(
                'posts',
                'id',
                'max',
                $id ==> 'post '.(string)($id as int),
                'Default Value',
            ),
        ];
    }
}
