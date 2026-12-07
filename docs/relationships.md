# Relationships

## Loading relationships

Generated direct relationships also have typed model relation labels. For an attached user, `await $user->getRelationValue(UsersRelations::posts)` loads and caches the posts. `await $user->load(UsersRelations::posts, UsersRelations::topPost)` eagerly reloads both relations on the same model. Use the same nested labels with model `load()` and `loadMissing()`. `loadMissing()` keeps cached parents, children, empty collections, and null values while fetching missing descendants. `relationLoaded()` checks the cache and `getRelation()` reads it. `refresh()` reloads the attached row and its cached relationships.

Use `Users::query($db)->with(UsersRelations::posts)->get()` to eager load direct relationships for the returned models in batches. `without()` removes selected relation labels and `withOnly()` replaces the selection. Pagination items carry the same loaded relations. To load a nested path, use `UsersRelations::posts->with(PostsRelations::author)` as the argument to the query’s `with()`. Multiple paths share the batches and cached model instances for their common prefixes. `without(UsersRelations::posts)` removes the posts selection and its nested paths.

## Many-to-many

A `belongs_to_many` relation specifies the pivot table and both pivot keys alongside the local and target columns. The generated `$user->following()` returns a filterable query backed by a subquery against the follows table. Use `Users::loadFollowing` to eager-load a set of parents in bounded queries. For writable pivots keyed by the pair, `$user->followingLinks()` can attach, detach, or sync typed target IDs. Writes lock the owning row and commit as one transaction. Singular relationships have batched loaders. A has-many relation also generates a batched count helper such as `Users::countPosts($db, $users)`, including zero counts.

## Relationship aggregates

Use `Users::query($db)->withCount(UsersRelations::posts)` or `withExists` to select relationship aggregates on attached models. Read a projection with `$user->getAggregate(UsersRelations::posts->count())`. The `withMin`, `withMax`, `withSum`, and `withAvg` methods take the related model’s field member. Pass a descriptor such as `UsersRelations::posts->count('published_posts', $scope)` to `withAggregate` to set an alias and apply typed related query constraints. Aggregates appear in `toArray()` and respect model visibility. Pagination uses the parent query’s rows and schema-column ordering. `refresh()` and whole-model saves reload the stored attributes and clear the projected snapshot.

## Through relationships

Generated models accept `has_one_through` and `has_many_through` relationships. Set `local` and `foreign` to the parent and target keys, then set `through`, `through_local`, and `through_foreign` for the intermediate table. The generated `load…` methods fetch relations for multiple parents in batches of 250 keys.

## Polymorphic relationships

Configure polymorphic relations with `morph_to` field and target mappings. Choose stable aliases for each type. `morph_one` and `morph_many` reference a child relation and alias. Polymorphic pivot relations add a type column and alias to ordinary pivot configuration. Generated APIs provide typed variants, eager loading, relation predicates and association updates. An ordered `has_one_of_many` or `morph_one` uses a primary-key tie break. A `has_one_of_many` selects one matching row per parent from non-null order values. Filters chained onto the relation query apply to that selected row. Use `latestOfMany()` or `oldestOfMany()` to rank by the related primary key. When given a different field label, both helpers break ties by the highest primary key. Use `ofManyColumns()` with an ordered vector of `tuple(RelatedFields::field, Direction::ASC)` pairs to select the smallest or largest value at successive tie breaks. An omitted primary key breaks remaining ties by its highest value. Pass a synchronous callback as the second argument to `ofManyColumns()` to restrict the candidates before ranking. The callback receives the typed related builder and can add `where` clauses or grouped filters. The callback runs once when `ofManyColumns()` configures the rank, and its filters apply to every ranking field. Set global-scope removals and post-selection filters on `getQuery()`. Candidate callbacks accept predicates only, so limits, ordering, and projections belong outside the callback.

Use `$user->profileNoteRelation()` or `$post->notesRelation()` to work with a direct `MorphOne` or `MorphMany` object. Chain typed filters on `getQuery()` and use `getResults()` to load the related model or models. `make()` builds an attached child, `create()` saves a new child, and `save($child)` assigns and persists an existing child. These writes set both morph fields and run model lifecycle callbacks. `MorphMany::one()` uses the same scoped query to retrieve a single child. Use `latestOfMany()`, `oldestOfMany()`, `ofMany()` or `ofManyColumns()` on a `MorphOne` to rank candidates within its declared morph type and owner key.

Use `$note->subjectRelation()` to work with a direct `MorphTo` object. `getResults()` and the existing `$note->subject()` both return the typed target. The relation accepts a `constrain(shape('post' => $callback))` option for the declared post scope, which receives a `PostsQuery`. Call `associate(new NotesSubjectPost($post))` to set the type and key and cache the selected model. `dissociate()` clears both fields for nullable relations. Call `save()` to persist either change.

Pass polymorphic labels such as `NotesRelations::subject` to `with()`, `load()`, and `loadMissing()`. Use `$subject->morphWith($selectPost, PostsRelations::author)` to load nested relations for the selected model type. The selector returns the matching model or null. Reverse polymorphic relations and polymorphic pivot relations support ordinary nested `with()` calls.

Use `$subject->morphWithCount(shape('post' => vec[PostsRelations::notes->count()], 'member' => vec[UsersRelations::posts->count()]))` in `with()` or `load()` to count relations on each concrete target. Read projected counts with `getAggregate()` on the loaded target. Chaining `morphWithCount()` replaces the list for each alias supplied. If the same relation has multiple independent count selections, the latest selection supplies its counts.

Use `$subject->constrain(shape('post' => (PostsQuery $query) ==> $query->where(#rating, 5.0)))` to filter a concrete target during eager loading. Chain `constrain()` with `morphWithCount()` and `morphWith()` to share one target plan. The latest callback for each alias configures its query once before key batching. A filtered target is stored as null in the relation cache. The generated `loadSubject()` helper also accepts per-alias constraints.

[Back to the documentation index](README.md)
