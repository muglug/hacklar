namespace Illuminate\Contracts\Database;

/**
 * Laravel's ModelIdentifier: the class, key, loaded relations and
 * connection a queued job stores in place of a model. The class is a
 * class name or, with the morph map in use, its alias.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class ModelIdentifier {
    protected static bool $useMorphMap = false;
    public ?string $class;
    public ?string $collectionClass = null;

    public function __construct(
        ?classname<nonnull> $class,
        public mixed $id,
        public vec<string> $relations,
        public ?string $connection,
    ) {
        $this->class = $class is nonnull && self::$useMorphMap
            ? \Illuminate\Database\Eloquent\Relations\Relation::getMorphAlias(
                $class,
            )
            : $class;
    }

    public function useCollectionClass(?string $collectionClass): this {
        $this->collectionClass = $collectionClass;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getClass(): ?string {
        $class = $this->class;
        if (self::$useMorphMap && $class is nonnull)
            return
                \Illuminate\Database\Eloquent\Relations\Relation::getMorphedModel(
                    $class,
                ) ??
                $class;
        return $class;
    }

    public static function useMorphMap(bool $useMorphMap = true): void {
        static::$useMorphMap = $useMorphMap;
    }
}
