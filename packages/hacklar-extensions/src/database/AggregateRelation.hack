namespace Hacklar;

/* HAKANA_IGNORE[InterfaceSingleImplementor] A common type lets count and existence accept labels with different related models. */
interface AggregateRelation<TModel> {
    public function count(): RelationAggregate<TModel, int>;
    public function exists(): RelationAggregate<TModel, bool>;
}
