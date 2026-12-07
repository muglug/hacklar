namespace Illuminate\Database\Eloquent;

use type HH\EnumClass\Label;
use type Hacklar\{ScopeExtension, ScopedUpdate};

final class SoftDeletingScope<TFields, TModel>
    implements ScopeExtension<TFields, TModel> {
    public function __construct(
        private Label<TFields, \Hacklar\Column<?string>> $deletedAt,
        private (function(
            TModel,
        ): dict<string, \HackCompat\Scalar>) $deletedValues,
    ) {}

    public function apply(
        Builder<TFields, TModel> $builder,
        TModel $_model,
    ): void {
        $builder->where($this->deletedAt, null);
    }

    public function extend(
        Builder<TFields, TModel> $builder,
        ScopedUpdate<TFields, TModel> $update,
    ): void {
        $builder->onDelete(
            $query ==>
                $update($query, ($this->deletedValues)($query->getModel())),
        );
    }
}
