namespace Hacklar;

use type Illuminate\Database\Eloquent\Builder;

final class QueryMacro<TFields, TModel, TRelations, TArguments, TResult> {
    private function __construct(
        private string $name,
        private (function(mixed): TArguments) $decodeArguments,
        private (function(mixed): TResult) $decodeResult,
    ) {}

    public static function make<
        TQueryFields,
        TQueryModel,
        TQueryModelRelations,
        <<__Enforceable>> reify TInput,
        <<__Enforceable>> reify TOutput,
    >(string $name): QueryMacro<
        TQueryFields,
        TQueryModel,
        TQueryModelRelations,
        TInput,
        TOutput,
    > {
        return new QueryMacro(
            $name,
            $value ==> $value as TInput,
            $value ==> $value as TOutput,
        );
    }

    public function name(): string {
        return $this->name;
    }

    public function handler(
        (function(
            Builder<TFields, TModel, TRelations>,
            TArguments,
        ): Awaitable<TResult>) $callback,
    ): QueryMacroHandler<TFields, TModel, TRelations> {
        $decode = $this->decodeArguments;
        return (
            Builder<TFields, TModel, TRelations> $builder,
            mixed $arguments,
        ) ==> $callback($builder, $decode($arguments));
    }

    public function result(mixed $value): TResult {
        return ($this->decodeResult)($value);
    }
}

type QueryMacroHandler<TFields, TModel, TRelations> = (function(
    Builder<TFields, TModel, TRelations>,
    mixed,
): Awaitable<mixed>);
