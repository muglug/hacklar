namespace Illuminate\Database\Eloquent;

use type HH\EnumClass\Label;

final class SoftDeletingScope<TFields, TModel>
    implements Scope<TFields, TModel> {
    public function __construct(
        private Label<TFields, \Lara\Column<?string>> $deletedAt,
        private (function(TModel): dict<string, \Lara\Scalar>) $deletedValues,
    ) {}

    public function apply(
        Builder<TFields, TModel> $builder,
        TModel $_model,
    ): void {
        $builder->where($this->deletedAt, null);
    }

    public function extend(
        Builder<TFields, TModel> $builder,
        (function(
            Builder<TFields, TModel>,
            dict<string, \Lara\Scalar>,
        ): Awaitable<int>) $update,
    ): void {
        $builder->onDelete(
            $query ==>
                $update($query, ($this->deletedValues)($query->getModel())),
        );
    }
}
