namespace Illuminate\Database\Concerns;

use namespace HH\Lib\{C, Math};
use type HH\EnumClass\Label;
use type Hacklar\Sql;
use type Illuminate\Database\MultipleRecordsFoundException;

/**
 * Laravel's BuildsQueries on the typed Eloquent builder: chunking, lazy
 * streams, first() and sole(). Callbacks are async and receive the
 * models; a callback returning false stops early. Laravel's paginator
 * factories are the Eloquent builder's own paginate methods, and tap(),
 * pipe(), when() and unless() are on the query builder (Conditionable),
 * which JoinClause shares.
 */
trait BuildsQueries<TFields, TModel> {
    require extends \Illuminate\Database\Query\Builder<TFields>;

    abstract const vec<string> PRIMARY_KEY;
    abstract public function get(): Awaitable<vec<TModel>>;
    abstract protected function getModelAttributes(
        TModel $model,
    ): \HackCompat\RawRow;
    abstract protected function primaryKeyName(): string;
    abstract protected function requireModel(
        ?TModel $model,
        \Illuminate\Database\Eloquent\MissingModelIds $ids = vec[],
    ): TModel;

    public async function first(): Awaitable<?TModel> {
        $models = await $this->limit(1)->get();
        return $models[0] ?? null;
    }

    public async function firstOrFail(): Awaitable<TModel> {
        return $this->requireModel(await $this->first());
    }

    public async function sole(): Awaitable<TModel> {
        $models = await $this->limit(2)->get();
        $count = C\count($models);
        if ($count > 1) throw new MultipleRecordsFoundException($count);
        return $this->requireModel(C\first($models));
    }

    // The models in pages of $count, ordered by the primary key unless the
    // query has an order. A callback returning false stops early, and the
    // result is then false. As in Laravel, the query's own offset and limit
    // bound the pages, and a count of zero runs no query.
    public async function chunk(
        int $count,
        (function(vec<TModel>, int): Awaitable<?bool>) $callback,
    ): Awaitable<bool> {
        $base = $this->clone();
        if (C\is_empty($base->orders) && C\is_empty($base->rawOrders)) {
            foreach (static::PRIMARY_KEY as $key)
                /* HAKANA_IGNORE[MixedAnyArrayAssignment] Hakana loses the builder type of $this->clone() in a generic trait. */
                $base->orders[$key] = \Hacklar\Direction::ASC;
        }
        $skip = $base->getOffset() ?? 0;
        $remaining = $base->getLimit();
        $page = 1;
        do {
            $limit =
                $remaining is null ? $count : Math\minva($count, $remaining);
            if ($limit <= 0) break;
            $models = await (clone $base)
                ->offset(($page - 1) * $count + $skip)
                ->limit($limit)
                ->get();
            $n = C\count($models);
            if ($n === 0) break;
            if ($remaining is nonnull)
                $remaining = Math\maxva($remaining - $n, 0);
            if (await $callback($models, $page) === false) return false;
            $page++;
        } while ($n === $count);
        return true;
    }

    public async function chunkMap<T>(
        (function(TModel): Awaitable<T>) $callback,
        int $count = 1000,
    ): Awaitable<vec<T>> {
        $mapped = new \HH\Lib\Ref(vec[]);
        await $this->chunk($count, async ($models, $_) ==> {
            foreach ($models as $model)
                $mapped->value[] = await $callback($model);
            return true;
        });
        return $mapped->value;
    }

    public function each(
        (function(TModel, int): Awaitable<?bool>) $callback,
        int $count = 1000,
    ): Awaitable<bool> {
        return $this->chunk($count, async ($models, $_) ==> {
            foreach ($models as $index => $model) {
                if (await $callback($model, $index) === false) return false;
            }
            return true;
        });
    }

    // Streams the models, reading $chunkSize at a time.
    public async function lazy(
        int $chunkSize = 1000,
    ): AsyncGenerator<int, TModel, void> {
        if ($chunkSize < 1)
            throw new \InvalidArgumentException(
                'The chunk size should be at least 1',
            );
        $base = $this->clone();
        if (C\is_empty($base->orders) && C\is_empty($base->rawOrders)) {
            foreach (static::PRIMARY_KEY as $key)
                /* HAKANA_IGNORE[MixedAnyArrayAssignment] Hakana loses the builder type of $this->clone() in a generic trait. */
                $base->orders[$key] = \Hacklar\Direction::ASC;
        }
        $page = 1;
        $index = 0;
        do {
            $models = await (clone $base)->forPage($page, $chunkSize)->get();
            foreach ($models as $model) {
                yield $index => $model;
                $index++;
            }
            $page++;
        } while (C\count($models) === $chunkSize);
    }

    // The column paged by id: the given one, or the single primary key.
    private function idColumnName<T as arraykey>(
        ?Label<TFields, \Hacklar\Column<T>> $column,
    ): string {
        return $column is null
            ? $this->primaryKeyName()
            : $this->column($column)->name();
    }

    // One page of up to $count models after (or, descending, before) the
    // last id seen, ordered by that column alone.
    private function pageAfterId(
        string $name,
        int $count,
        ?arraykey $lastId,
        bool $descending,
        bool $resetOffset = false,
    ): Awaitable<vec<TModel>> {
        $page = $this->clone();
        if ($resetOffset) $page = $page->offset(0);
        $page->orders = dict[
            $name => $descending
                ? \Hacklar\Direction::DESC
                : \Hacklar\Direction::ASC,
        ];
        $page->rawOrders = vec[];
        if ($lastId is nonnull)
            $page = $page->whereRaw(Sql::compare(
                $name,
                $descending ? \Hacklar\Comparison::LT : \Hacklar\Comparison::GT,
                $lastId,
            ));
        return $page->take($count)->get();
    }

    // The id of the last model of a chunk, read from the $alias attribute.
    protected function getLastIdFromChunk(
        vec<TModel> $result,
        string $alias,
    ): arraykey {
        $last = C\lastx($result);
        $id = $this->getModelAttributes($last)[$alias] ?? null;
        invariant($id is arraykey, 'Chunked models need an id in %s', $alias);
        return $id;
    }

    // Like chunk, but each page starts after the last id of the one before,
    // so rows changed during the run are neither skipped nor repeated. The
    // column defaults to the primary key; the alias names the attribute the
    // last id is read from when it differs from the column.
    public function chunkById<T as arraykey>(
        int $count,
        (function(vec<TModel>, int): Awaitable<?bool>) $callback,
        ?Label<TFields, \Hacklar\Column<T>> $column = null,
        ?string $alias = null,
    ): Awaitable<bool> {
        return $this->orderedChunkById($count, $callback, $column, $alias);
    }

    public function chunkByIdDesc<T as arraykey>(
        int $count,
        (function(vec<TModel>, int): Awaitable<?bool>) $callback,
        ?Label<TFields, \Hacklar\Column<T>> $column = null,
        ?string $alias = null,
    ): Awaitable<bool> {
        return
            $this->orderedChunkById($count, $callback, $column, $alias, true);
    }

    public async function orderedChunkById<T as arraykey>(
        int $count,
        (function(vec<TModel>, int): Awaitable<?bool>) $callback,
        ?Label<TFields, \Hacklar\Column<T>> $column = null,
        ?string $alias = null,
        bool $descending = false,
    ): Awaitable<bool> {
        $name = $this->idColumnName($column);
        $lastId = null;
        $skip = $this->getOffset() ?? 0;
        $remaining = $this->getLimit();
        $page = 1;
        do {
            $limit =
                $remaining is null ? $count : Math\minva($count, $remaining);
            if ($limit <= 0) break;
            $models = await $this->pageAfterId(
                $name,
                $limit,
                $lastId,
                $descending,
                $skip > 0 && $page > 1,
            );
            $n = C\count($models);
            if ($n === 0) break;
            if ($remaining is nonnull)
                $remaining = Math\maxva($remaining - $n, 0);
            if (await $callback($models, $page) === false) return false;
            $lastId = $this->getLastIdFromChunk($models, $alias ?? $name);
            $page++;
        } while ($n === $count);
        return true;
    }

    public function eachById<T as arraykey>(
        (function(TModel, int): Awaitable<?bool>) $callback,
        int $count = 1000,
        ?Label<TFields, \Hacklar\Column<T>> $column = null,
        ?string $alias = null,
    ): Awaitable<bool> {
        return $this->chunkById(
            $count,
            async ($models, $page) ==> {
                foreach ($models as $index => $model) {
                    $position = ($page - 1) * $count + $index;
                    if (await $callback($model, $position) === false)
                        return false;
                }
                return true;
            },
            $column,
            $alias,
        );
    }

    protected async function orderedLazyById<T as arraykey>(
        int $chunkSize = 1000,
        ?Label<TFields, \Hacklar\Column<T>> $column = null,
        ?string $alias = null,
        bool $descending = false,
    ): AsyncGenerator<int, TModel, void> {
        if ($chunkSize < 1)
            throw new \InvalidArgumentException(
                'The chunk size should be at least 1',
            );
        $name = $this->idColumnName($column);
        $lastId = null;
        $index = 0;
        do {
            $models = await $this->pageAfterId(
                $name,
                $chunkSize,
                $lastId,
                $descending,
            );
            foreach ($models as $model) {
                yield $index => $model;
                $index++;
            }
            $n = C\count($models);
            if ($n > 0)
                $lastId = $this->getLastIdFromChunk($models, $alias ?? $name);
        } while ($n === $chunkSize);
    }
}
