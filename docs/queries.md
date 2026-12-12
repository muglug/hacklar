# Typed queries

With a default database connection open, import `Illuminate\Support\Facades\DB` and use a [generated table label](schema.md) to start a query.

```hack
$user = await DB::table(#users)->where(#email, $email)->first();
$names = await DB::table(#users, 'u')->orderBy(#id)->pluck(#name);
```

Each call creates a fresh `UsersQuery` on the facade's default connection. It retains the model's scopes, typed columns, projections and write shapes. The optional second argument sets the SQL alias. Labels follow SQL table names even when the model has a custom class name.

Use `Users::query()` for the model's configured connection or `Users::query($tx)` for an explicit transaction. To migrate an existing `DB::table(Users::class, 'u')` call, use `DB::table(#users, 'u')` or `DB::query(Users::class)->from('u')`. The connection method `$db->table(Users::class, 'u')` still accepts a class.

## Queries on an explicit connection

The example assumes `$db` is a `\Illuminate\Database\Connection`. Import `App\Models\Users` and `Hacklar\Direction`.

```hack
$users = Users::query($db);
$summary = await (clone $users)->whereBetween(#score, 10, 50)
    ->whereLike(#name, 'A%')->orderBy(#id, Direction::DESC)->limit(20)->getSummary();
// vec<UsersSummary>, with required id and name fields

$names = await (clone $users)->whereIn(#id, vec[1, 2])->pluck(#name); // vec<string>

await $db->transaction(async $tx ==> {
    await Users::insert($tx, shape('id' => 2, 'name' => 'Bea', 'email' => 'bea@example.org'));
    await Users::query($tx)->where(#id, 2)->update(shape('score' => 12));
});

$ada = await Users::find($db, 1);
if ($ada is nonnull) {
    $ada->name = 'Ada Lovelace';
    await $ada->save();
    await $ada->update(shape('score' => 12));
    await $ada->refresh();
    $name = $ada->name; // string
}
$postsByUser = await Users::loadPosts($db, await $users->get());
```

For a single string primary key, set `generated_key` to `uuid4`, `uuid7` or `ulid` in the model configuration to generate a key when the insert omits it. Supplying a key preserves its value. Column labels carry the table and value type. Builders mutate the current query, as in PHP Laravel. Clone a query explicitly before branching from it. Read APIs include typed projections, counts, offset pagination, and primary-key chunks. `chunkById` awaits the consumer once per page in ascending primary-key order. `paginate` counts matches and fetches the requested page when matches exist. Use `simplePaginate` for offset pages without a count, or `cursorPaginate` for forward and backward navigation over indexed, non-null columns. Finish a compound cursor order with a unique key. `Pagination` reads a named page parameter and builds links with optional query-string preservation. Bind the query to a transaction when the two reads need a shared database snapshot.

## Pagination

Eloquent pagination returns Laravel-style paginator objects. Call `items()` for the attached models and `nextPageUrl()` or `previousPageUrl()` for navigation. The first pagination argument is the page size, which defaults to the model's `getPerPage()` setting. Pass an explicit page or cursor using that argument's name. During HTTP requests the paginator reads its named page or cursor input and uses the request path. Call `withQueryString()` on either paginator to keep active filters in its links.

Call `links()` or `render()` for XHP pagination controls. Length-aware paginators render numbered pages and expose the same link data through `linkCollection()`. Use `onEachSide()` to adjust the number of neighboring page links. Simple offset and cursor paginators render previous and next controls.

Pass an XHP view callback and optional view data to either method. The callback receives the paginator's navigation interface, the link vector, and the view data. Set a default with `Paginator::defaultView()` for numbered controls or `Paginator::defaultSimpleView()` for both simple offset and cursor controls. Pass `null` to restore the built-in view.

Pass an item projection to `toArray()` or `toJson()` to export a paginator's data and navigation fields. For example, `$page->toArray($user ==> shape('id' => $user->id))` retains the pagination metadata and selects only the ID from each result.

## Retrieving single models

Use `firstOrFail()` to require a matching model or `sole()` to require exactly one. Both work on generated queries and direct relations. Keyed models also expose `findOrFail()` with the same typed arguments as `find()`. HTTP handlers render a missing model as a 404. `sole()` raises `MultipleRecordsFoundException` when at least two rows match.

## Local scopes

Use `$query->callScope($q ==> $q->where(#score, 10, Hacklar\Comparison::GT))` to apply a typed local scope. Pass several synchronous callbacks to `scopes()` to apply them in order. Each callback receives the current concrete query. It may capture typed arguments and set ordering or limits. Predicates it adds form their own group.

Declare a model instance method with `<<Scope>>` from `Illuminate\Database\Eloquent\Attributes` or use a `scopeMethod()` declaration. To apply it with `callNamedScope<ModelClass>('method', $callback)`, pass a callback that receives the query model and builder and can capture typed arguments for the method. The query checks the model type and scope declaration before calling the callback and groups the predicates it adds.

## Global scopes, macros and result hooks

Register a global scope with `Model::addGlobalScope('name', $callback)` or a typed `Scope` instance. The scope receives a builder with the model's column labels. Queries apply scoped conditions on a clone, and `withoutGlobalScope` or `withoutGlobalScopes` removes selected restrictions from a builder. Instance refreshes and queued model restoration use unscoped primary reads.

Declare scopes on a model subclass or a trait with `<<ScopedBy(VisibleUserScope::class)>>`. Each listed class implements `Hacklar\ModelScopeProvider` and returns a `ModelScopeRegistration::forModel<Users>()` with a callback that registers its scope on the supplied model. Declarations from the parent, subclass, and its directly used traits register in that order on the first construction of each concrete model. Programmatic registrations and query-level scope removal use the same registry.

Implement `Hacklar\ScopeExtension` when a global scope also configures builder behavior. Its `extend()` runs as each builder installs the scope. Define a typed macro with `QueryMacro::make<UsersFields, Users, int, int>('countAfterId')`, register its async callback with `macro()`, and invoke it with `await $query->callMacro($macro, $id)`. Removing the scope predicate keeps the operations already installed on that builder.

Use `afterQuery()` to observe or replace the hydrated models after eager loading. Callbacks can run synchronously or asynchronously. Return null to retain the current result or a vector to replace it. Pagination uses the transformed items and keeps the SQL total when available.

## Soft deletes

Set `soft_deletes` to `true` in a keyed, writable model's schema configuration to use its nullable `deleted_at` column. Set it to a column name to select a different nullable string column. Queries exclude soft-deleted rows by default. Use `withTrashed`, `withoutTrashed`, or `onlyTrashed` to control selection, `restore` to clear the deletion timestamp, and `forceDelete` to remove a row permanently. Writable queries also have `restoreOrCreate($key, $values)` and `createOrRestore($key, $values)`. The former looks up the key first. The latter attempts creation first. Both look up the key on the primary connection after a duplicate-key error and return the attached model after running its restore lifecycle. Composite keys use a typed shape of primary-key values. The creation values follow the model factory’s required fields and defaults. A create attempt inside a transaction uses a savepoint, so a failed attempt rolls back database writes made by its listeners.

## Text search

Generated queries can search declared text columns; see [Search](search.md).

[Back to the documentation index](README.md)
