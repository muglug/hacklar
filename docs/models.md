# Models

Models are generated from SQL schema snapshots; see [Schema, migrations and seeding](schema.md).

## Attributes

Generated models extend `Illuminate\Database\Eloquent\Model`. Ordinary reads, including `find`, `get`, `first`, and pagination items, return attached models. `create` returns an attached model for tables that support instance inserts. Scalar columns use mutable, typed public properties named after their SQL columns. Typed `getAttribute(#name)` and `setAttribute(#name, $value)` also work with property-backed columns and provide access to encrypted attributes and schema names reserved by the framework. Use a `readonly Users` parameter when a function only inspects a model. References share in-place edits, and an explicit `clone` gives you a separate model with its own column values.

Use `attributesToArray()` for a cast-aware projection of model attributes. A subclass can define `HIDDEN` and `VISIBLE` defaults, and `makeHidden()` and `makeVisible()` adjust the individual instance. A hidden field takes precedence over the visible list. The projection filters hidden columns before casting them, including encrypted columns. Use `toArray()` to include loaded relationships or `relationsToArray()` for the relationships alone. Visibility uses the relation’s declared name. Relationship keys in the result use snake case by default. Circular references contribute the repeated model’s attributes.

## Casts

Generated models discover export casts from SQL types. `JSON` decodes to Hack containers, `BOOLEAN` exports a bool, decimal columns preserve their declared scale, and date and datetime columns export ISO timestamps. Public properties, column labels, and writes use the typed storage values. Override `casts()` for model defaults or call `mergeCasts()` for a single instance. Built-ins include `object`, `decimal:2`, `date`, `datetime`, `immutable_datetime`, and `timestamp`. Specify a date format after the colon to customize date serialization. Encrypted columns keep their configured storage codec.

Implement `Illuminate\Contracts\Database\Eloquent\CastsAttributes` to convert a scalar column without a custom encoder to a mutable value object. The cast's pure `set()` returns the scalar used for writes and dirty tracking. Bind the cast in model methods with `getClassCastableAttributeValue<?string, Bio>(#bio, $caster)` and `setClassCastableAttribute(#bio, $caster, $value)`, reusing the caster for repeated reads. Object edits are reflected in `getAttribute()`, dirty tracking, export, and whole-row saves. `update(shape(...))` keeps cached edits for other columns pending. A changed public backing column takes precedence if it conflicts with its cached object. Refreshing the row discards pending object changes, and cloning snapshots the pending scalar values for an independent copy.

For a value object backed by multiple columns, pair typed labels with `$this->pairCastColumns($this->castColumn(#name), $this->castColumn(#bio))`. The paired cast reads and writes a `(string, ?string)` tuple. Pairs can be nested to bind more columns. Pass the column group to `getClassCastableAttributeValues()` and `setClassCastableAttributes()`. Direct edits and partial updates take precedence on each affected column, and the other columns retain their pending cast values. Active cast bindings use distinct backing columns.

## Accessors and setters

Override `attributeAccessors()` in a model subclass to bind export names to typed methods. An accessor for a stored column takes precedence over its export cast. Use `<<Appends('display_name')>>` from `Illuminate\Database\Eloquent\Attributes` or call `append('display_name')` on an instance to include a computed field. Use `setAppends()` to replace the list and `withoutAppends()` to clear it. Visibility applies before accessors run. Read computed values directly through the typed methods when working with a model, and use column labels or public properties for persisted fields.

Return `Attribute::get(() ==> $this->displayName())->shouldCache()` from `attributeAccessors()` to cache a scalar or nullable export value. `Illuminate\Database\Eloquent\Casts\Attribute` caches objects by default and supports `withoutObjectCaching()`. The cache belongs to the model instance and refreshes when its stored attributes change or its row is reloaded. Use cached accessors for values derived from model columns.

Override `attributeSetters()` with descriptors such as `$this->attributeSetter<string>(#name, (string $name) ==> Str\trim($name))` to normalize typed assignments through `setAttribute()`, `fill()`, and `update()`. Public property assignments retain their storage values directly.

## Saving and writing

For an existing model, `save()` writes all schema-writable columns except primary keys, `id`, and the creation timestamp. It refreshes the configured update timestamp and reloads the saved row from the primary into the same object. `update(shape(...))` writes the accepted supplied fields and the update timestamp. It refreshes those fields from the primary and keeps other pending property edits dirty. For tables with a primary key, `fresh()` loads a separate model and `refresh()` reloads the same instance. Use `toRow()`, `findRow()`, or `Hacklar\EloquentRows` when a caller needs a shape.

Generated writes accept separate insert and update shapes. Updates and deletes accept unfiltered queries, as in PHP Laravel. Bulk inserts use one multi-row statement and require matching field sets across rows. Upserts use the driver's conflict syntax. Direct relationships return typed objects such as `HasMany` and `BelongsTo`. Use `getResults()` for the relation's result and `getQuery()` to add typed filters. Batched loaders collect results for keyed parents and include empty groups for missing children.

Generated models use their schema write fields as the default mass-assignment allowlist. Set `fillable` to replace the allowlist, or configure `guarded` to start with an empty allowlist and deny selected columns. Constructors, `create`, `fill`, and instance `update` apply those rules. Direct property assignments and typed `setAttribute` calls bypass mass-assignment restrictions. Enable `preventSilentlyDiscardingAttributes` to receive an exception when a model discards input.

Model inserts fill omitted `created_at` and `updated_at` string columns when the schema defines them. On an attached model, `save()` replaces the update timestamp with the current time and preserves the stored creation timestamp. A partial `update()` can explicitly supply the update timestamp. Set `timestamps` to `false` to disable automatic writes or map `created_at` and `updated_at` to custom columns. Raw inserts retain the SQL schema's required fields.

Bulk query updates fill the configured update timestamp when the column is writable and the update omits it. Explicit values, including null on nullable columns, take precedence. Query `touch()` updates only the configured update timestamp and returns the number of affected rows or null when automatic timestamps are unavailable. Pass a writable string field label such as `touch(#updated_at)` to select that field explicitly, including inside `withoutTimestamps()`.

For models with timestamps enabled, `upsert()` fills omitted optional insert timestamps. On conflict, the incoming update timestamp is used unless the changes shape supplies one. Non-nullable insert fields with no default are required in the upsert input.

Use `Users::query($db)->upsert($rows, vec[UsersFields::email])` or `Users::upsertMany($db, $rows, vec[UsersFields::email])` to write a batch. SQLite matches the selected unique columns. MySQL resolves conflicts against the table's unique indexes. By default, a conflict copies the writable fields supplied in the input. Pass a vector of field members as the final argument to select which incoming values to copy. An empty update vector inserts rows unless automatic timestamps supply an update column. Batch rows must share the same fields after automatic timestamps are filled.

## Model events

Register Eloquent callbacks with lifecycle methods such as `Users::saving($callback)` or use `Users::observe(dict['created' => $callback])` for an observer map. Callbacks receive the live model. Return `null` to continue, `Hacklar\EventDecision::allow()` to finish a before-event and proceed, or `Hacklar\EventDecision::veto()` to stop a before-event and prevent the write. Async callbacks return the same values. A veto during an after-event only stops propagation. Use `saveQuietly`, `updateQuietly`, `deleteQuietly`, `touchQuietly`, or `withoutEvents` to suppress events in the current async operation.

Override `customModelEvents()` to map lifecycle names to `Hacklar\ModelEventDispatch::using($dispatcher, $factory)`. The factory builds a typed event from the model. Custom listeners run before named listeners, and an empty result falls back to the named listeners. After-commit listeners use the model connection’s active transaction.

Resolve `Hacklar\ModelEvents` from the application and register callbacks on its dispatcher to observe lifecycle events across models. `ModelLifecycleEvent::model<Users>()` returns the live model when its type matches. Application listeners run after the model’s exact listeners and use the same veto and transaction rules. HTTP and console kernels select their application’s dispatcher. For standalone operations, use `$app->runWithModelEvents($callback)`.

Use `Users::setEventDispatcher($dispatcher, $callback)` to replace the application-level dispatcher within a callback and its async work. `unsetEventDispatcher($callback)` suppresses model events within that scope. To remove model-specific callbacks for selected phases, use `Users::forgetModelEventListeners('saving', 'saved')`.

Use `<<ObservedBy(FirstObserver::class, SecondObserver::class)>>` on a model to register typed observer providers when it boots. Each provider implements `Hacklar\ModelObserverProvider` and builds its listener map with `ModelObserverRegistration::forModel<T>()`. Parent observers register first. You can also pass a provider’s registration directly to `observe()`.

The extension package retains the legacy `RecordRepository` service. Set `record_events` on a table to generate its typed records class, such as `UsersRecords`. This service's callbacks and automatic transactions are extension behavior. Attached models dispatch `saving`, `creating`, `created`, `updating`, `updated`, `saved`, `deleting`, `deleted` and `retrieved` through `fireModelEvent`.

## Encrypted columns

See [Encryption](encryption.md#encrypted-model-columns).

[Back to the documentation index](README.md)
