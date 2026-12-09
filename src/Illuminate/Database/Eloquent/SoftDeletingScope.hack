namespace Illuminate\Database\Eloquent;

use type HH\EnumClass\Label;
use type Hacklar\{ScopeExtension, ScopedUpdate};

final class SoftDeletingScope<TFields, TModel, TRelations>
    implements ScopeExtension<TFields, TModel, TRelations> {
    public function __construct(
        private Label<TFields, \Hacklar\Column<?string>> $deletedAt,
        private (function(
            TModel,
        ): dict<string, \HackCompat\Scalar>) $deletedValues,
    ) {}

    public function apply(
        Builder<TFields, TModel, TRelations> $builder,
        TModel $model,
    ): void {
        $builder->where($this->deletedAt, null);
    }

    public function extend(
        Builder<TFields, TModel, TRelations> $builder,
        ScopedUpdate<TFields, TModel, TRelations> $update,
    ): void {
        $builder->onDelete(
            $query ==>
                $update($query, ($this->deletedValues)($query->getModel())),
        );
    }
}
