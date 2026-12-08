namespace Illuminate\Database\Eloquent\Factories;

use namespace HH\Lib\C;

use type HackCompat\Database\EloquentModel;
use type Illuminate\Database\Eloquent\Attributes\UseFactory;

/**
 * Laravel's HasFactory. newFactory() returns the model's typed factory;
 * bin/models emits it for the factory named in a model's "factory" option
 * (with the UseFactory attribute), where Laravel constructs the class named
 * by $factory or UseFactory. factory() takes a count and attribute state;
 * Laravel's callable first argument is a stateUsing() call here.
 */
trait HasFactory<TModel as EloquentModel, TFactory as Factory<TModel>> {
    abstract protected static function newFactory(): TFactory;

    <<__NeedsConcrete>>
    public static function factory(
        ?int $count = null,
        dict<string, mixed> $state = dict[],
    ): TFactory {
        $factory = static::newFactory();
        if ($count is nonnull) $factory = $factory->count($count);
        return C\is_empty($state) ? $factory : $factory->state($state);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected static function getUseFactoryAttribute(): ?string {
        return (new \ReflectionClass(static::class))
            ->getAttributeClass(UseFactory::class)
            ?->factoryClass;
    }
}
