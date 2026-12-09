namespace HackCompat\Database;

use type Hacklar\{RelationAggregateFunction, Sql};

/**
 * One morph type of a whereHasMorph() family call. Laravel takes the
 * morph types by class name or "*" and one closure that receives each
 * type's query; Hack cannot type one closure over different queries, so
 * each type is given with its own typed query, already narrowed by the
 * caller. MorphTo::morphTypeQueries() builds unconstrained ones.
 */
final class MorphTypeQuery {
    private function __construct(
        private string $alias,
        private (function(?Sql, string, string, string): Sql) $count,
    ) {}

    // The morph alias stored in the type column, with the type's query.
    public static function of<TFields, TModel, TRelations>(
        string $alias,
        \Illuminate\Database\Eloquent\Builder<TFields, TModel, TRelations>
            $query,
    ): MorphTypeQuery {
        return new MorphTypeQuery(
            $alias,
            ($extra, $parentTable, $foreignKey, $ownerKey) ==> {
                $typed = $query->clone();
                if ($extra is nonnull) $typed->whereRaw($extra);
                return $typed->relationAggregateSql(
                    RelationAggregateFunction::Count,
                    null,
                    $parentTable,
                    $foreignKey,
                    $ownerKey,
                    null,
                );
            },
        );
    }

    public function alias(): string {
        return $this->alias;
    }

    // The count of the type's rows whose owner key matches the parent's
    // foreign key, narrowed by the extra condition.
    public function countSql(
        string $parentTable,
        string $foreignKey,
        string $ownerKey,
        ?Sql $extra = null,
    ): Sql {
        return ($this->count)($extra, $parentTable, $foreignKey, $ownerKey);
    }
}
