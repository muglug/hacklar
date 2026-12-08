namespace Illuminate\Database\Query;

// Laravel's JoinLateralClause: a join over a correlated subquery, compiled
// "JOIN LATERAL (subquery) AS alias ON TRUE" on MySQL.
final class JoinLateralClause<TParentFields, TFields>
    extends JoinClause<TParentFields, TFields> {}
