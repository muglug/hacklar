namespace Illuminate\Database\Eloquent\Factories;

use type HackCompat\Database\EloquentModel;
use type Hacklar\AggregateRelationLabel;

/**
 * Laravel's BelongsToRelationship for for(): resolves the parent once,
 * from a factory (or a recycled model) or a given model, and supplies the
 * foreign key attribute named by the child's typed belongs-to label.
 */
final class BelongsToRelationship<
    TModel as EloquentModel,
    TRelatedFields,
    TParent as EloquentModel,
    TParentRelations,
    TResult,
> {
    protected ?mixed $resolved = null;
    private bool $isResolved = false;

    public function __construct(
        protected Factory<TParent> $factory,
        // The label resolved on the model it is used for.
        protected (function(TModel): AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TParent,
            TParentRelations,
            TResult,
        >) $relationship,
        protected ?TParent $model = null,
    ) {}

    public async function attributesFor(
        TModel $model,
    ): Awaitable<dict<string, mixed>> {
        $relationship = ($this->relationship)($model);
        return dict[
            $relationship->getParentKeyName() =>
                await $this->resolver($relationship->getRelatedKeyName()),
        ];
    }

    protected async function resolver(string $key): Awaitable<mixed> {
        if ($this->isResolved) return $this->resolved;
        $instance = $this->model;
        if ($instance is null) {
            $recycled = $this->factory
                ->getRandomRecycledModel($this->factory->modelName());
            $instance = $recycled;
            if ($instance is null)
                $instance = await $this->factory->createOne();
        }
        $this->resolved = $instance->getAttributeByName($key);
        $this->isResolved = true;
        return $this->resolved;
    }

    public function recycle(
        Recycled $recycle,
        ?\Hacklar\Executor $executor = null,
    ): this {
        $this->factory =
            $this->factory->recycle($recycle)->onExecutor($executor);
        return $this;
    }
}
