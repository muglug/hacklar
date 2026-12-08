namespace Illuminate\Database\Eloquent;

type ModelAttributeInfo = shape(
    'name' => string,
    'type' => ?string,
    'increments' => bool,
    'nullable' => ?bool,
    'default' => mixed,
    'unique' => ?bool,
    'fillable' => bool,
    'hidden' => bool,
    'appended' => ?bool,
    'cast' => ?string,
);
type ModelRelationInfo = shape(
    'name' => string,
    'type' => string,
    'related' => string,
);
type ModelEventInfo = shape('event' => string, 'class' => string);
type ModelObserverInfo = shape('event' => string, 'observer' => vec<string>);

/**
 * Laravel's ModelInfo: what ModelInspector found. Laravel's ArrayAccess is
 * offered as explicit offsetExists() and offsetGet() methods, since Hack
 * classes cannot implement ArrayAccess; the collections are vecs.
 */
final class ModelInfo
    implements \Illuminate\Contracts\Support\Arrayable<string, mixed> {
    public function __construct(
        public string $class,
        public string $database,
        public string $table,
        public ?string $policy,
        public vec<ModelAttributeInfo> $attributes,
        public vec<ModelRelationInfo> $relations,
        public vec<ModelEventInfo> $events,
        public vec<ModelObserverInfo> $observers,
        public string $collection,
        public string $builder,
        public ?string $resource,
    ) {}

    public function toArray(): dict<string, mixed> {
        return dict[
            'class' => $this->class,
            'database' => $this->database,
            'table' => $this->table,
            'policy' => $this->policy,
            'attributes' => $this->attributes,
            'relations' => $this->relations,
            'events' => $this->events,
            'observers' => $this->observers,
            'collection' => $this->collection,
            'builder' => $this->builder,
            'resource' => $this->resource,
        ];
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetExists(string $offset): bool {
        return \HH\Lib\C\contains_key($this->toArray(), $offset);
    }

    public function offsetGet(string $offset): mixed {
        $values = $this->toArray();
        if (!\HH\Lib\C\contains_key($values, $offset))
            throw new \InvalidArgumentException(
                'Property '.$offset.' does not exist.',
            );
        return $values[$offset];
    }

    public function offsetSet(
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        string $offset,
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        mixed $value,
    ): void {
        throw new \LogicException(
            nameof self.' may not be mutated using array access.',
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetUnset(
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        string $offset,
    ): void {
        throw new \LogicException(
            nameof self.' may not be mutated using array access.',
        );
    }
}
