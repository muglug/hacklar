namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type HackCompat\Database\EloquentModel;
use type Illuminate\Database\Eloquent\Attributes\{
    CollectedBy,
    UseEloquentBuilder,
    UsePolicy,
};

/**
 * Laravel's ModelInspector: describes a model's table columns, relations,
 * events and classes, for model:show.
 *
 * Hack differences:
 * - inspect() takes the model class; Laravel also qualifies a bare name
 *   against the application namespace and resolves it from the container.
 *   The model is built on the resolver's connection
 *   (Model::setConnectionResolver), the named one when given.
 * - Relations come from the list bin/models generates
 *   (relationDefinitions()), where Laravel reflects over the model's
 *   methods and reads their source. Virtual attributes from accessor
 *   methods are left out: generated models have no get*Attribute methods.
 * - Custom events and observers are closures here, reported as Closure;
 *   observers come from the model's own listener registry.
 * - The policy is the one the given resolver returns (pass
 *   $c ==> $gate->getPolicyFor($c)), or the model's UsePolicy attribute;
 *   the collection and builder classes are the model's CollectedBy and
 *   UseEloquentBuilder attributes, or the defaults.
 */
final class ModelInspector {
    public function __construct(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        private ?(function(string): mixed) $policyFor = null,
    ) {}

    public async function inspect(
        class<EloquentModel> $class,
        ?string $connection = null,
    ): Awaitable<ModelInfo> {
        $model = $class::newModelOn(Model::resolveConnection($connection));
        if ($connection is null && $model->getConnectionName() is nonnull)
            $model = $class::newModelOn(
                Model::resolveConnection($model->getConnectionName()),
            );
        $db = self::connectionOf($model);
        return new ModelInfo(
            \get_class($model),
            $db->getName(),
            $model->getTable(),
            $this->getPolicy($model),
            await $this->getAttributes($model, $db),
            $this->getRelations($model),
            $this->getEvents($model),
            $this->getObservers($model),
            $this->getCollectedBy($model),
            $this->getBuilder($model),
            $this->getResource($model),
        );
    }

    protected async function getAttributes(
        EloquentModel $model,
        \Illuminate\Database\Connection $db,
    ): Awaitable<vec<ModelAttributeInfo>> {
        $schema = $db->getSchemaBuilder();
        $table = $model->getTable();
        $columns = await $schema->getColumns($table);
        $indexes = await $schema->getIndexes($table);
        $casts = $this->getCastsWithDates($model);
        return Vec\map(
            $columns,
            $column ==> shape(
                'name' => $column['name'],
                'type' => $column['type'],
                'increments' => $column['auto_increment'],
                'nullable' => $column['nullable'],
                'default' => $model->getAttributes()[$column['name']] ??
                    $column['default'],
                'unique' => self::columnIsUnique($column['name'], $indexes),
                'fillable' => $model->isFillable($column['name']),
                'hidden' => self::attributeIsHidden($column['name'], $model),
                'appended' => null,
                'cast' => $this->getCastType($column['name'], $casts),
            ),
        );
    }

    protected function getRelations(
        EloquentModel $model,
    ): vec<ModelRelationInfo> {
        return $model->relationDefinitions();
    }

    protected function getEvents(EloquentModel $model): vec<ModelEventInfo> {
        return Vec\map(
            $model->getDispatchedEventNames(),
            $event ==> shape('event' => $event, 'class' => 'Closure'),
        );
    }

    protected function getCollectedBy(EloquentModel $model): string {
        return self::classAttribute<CollectedBy>($model)?->collectionClass ??
            nameof \Illuminate\Database\Eloquent\Collection;
    }

    protected function getBuilder(EloquentModel $model): string {
        return
            self::classAttribute<UseEloquentBuilder>($model)?->builderClass ??
            \get_class($model->newQuery());
    }

    // Generated models cast every column from its schema type; a string
    // column needs no cast, so it reports none, as an uncast Laravel
    // attribute does.
    protected function getCastType(
        string $column,
        dict<string, string> $casts,
    ): ?string {
        $cast = $casts[$column] ?? null;
        return $cast === 'string' ? null : $cast;
    }

    protected function getPolicy(EloquentModel $model): ?string {
        $resolve = $this->policyFor;
        if ($resolve is nonnull) {
            $policy = $resolve(\get_class($model));
            if ($policy is nonnull)
                return \is_object($policy) ? \get_class($policy) : null;
        }
        return self::classAttribute<UsePolicy>($model)?->class;
    }

    protected function getObservers(
        EloquentModel $model,
    ): vec<ModelObserverInfo> {
        $observers = vec[];
        foreach ($model->getEventListenerCounts() as $event => $count)
            $observers[] = shape(
                'event' => $event,
                'observer' => Vec\fill($count, 'Closure'),
            );
        return $observers;
    }

    protected function getResource(EloquentModel $model): ?string {
        try {
            return \get_class($model->toResource());
        } catch (\LogicException $_) {
            return null;
        }
    }

    protected function getCastsWithDates(
        EloquentModel $model,
    ): dict<string, string> {
        return Dict\merge(
            Dict\fill_keys(
                Vec\filter($model->getDates(), $date ==> $date !== ''),
                'datetime',
            ),
            $model->getCasts(),
        );
    }

    protected static function attributeIsHidden(
        string $attribute,
        EloquentModel $model,
    ): bool {
        if (!C\is_empty($model->getHidden()))
            return C\contains($model->getHidden(), $attribute);
        if (!C\is_empty($model->getVisible()))
            return !C\contains($model->getVisible(), $attribute);
        return false;
    }

    protected static function columnIsUnique(
        string $column,
        vec<\Illuminate\Database\Schema\SchemaIndex> $indexes,
    ): bool {
        return C\any(
            $indexes,
            $index ==> C\count($index['columns']) === 1 &&
                $index['columns'][0] === $column &&
                $index['unique'],
        );
    }

    private static function connectionOf(
        EloquentModel $model,
    ): \Illuminate\Database\Connection {
        $db = $model->getConnection();
        if ($db is \Hacklar\ReadWriteConnection) return $db->writer();
        if ($db is \Illuminate\Database\Connection) return $db;
        throw new \LogicException(Str\format(
            'Model [%s] is not on a database connection',
            \get_class($model),
        ));
    }

    private static function classAttribute<
        <<__Enforceable>> reify TAttribute as \HH\ClassAttribute,
    >(EloquentModel $model): ?TAttribute {
        return (new \ReflectionObject($model))->getAttributeClass(
            /* HAKANA_IGNORE[InvalidArgument] A reified ClassAttribute class is a class attribute class. */
            \HH\ReifiedGenerics\get_class_from_type<TAttribute>(),
        );
    }
}
