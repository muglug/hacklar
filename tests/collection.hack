namespace Hacklar\Test;

use namespace HH\Lib\{C, Str};
use type Illuminate\Support\{
    Collection,
    ItemNotFoundException,
    MultipleItemsFoundException,
};

type CollectionRow = shape('name' => string, 'score' => int, 'team' => string);

function collection_rows(): \Illuminate\Support\Collection<int, CollectionRow> {
    return new \Illuminate\Support\Collection(vec[
        shape('name' => 'ada', 'score' => 3, 'team' => 'red'),
        shape('name' => 'bob', 'score' => 1, 'team' => 'blue'),
        shape('name' => 'cy', 'score' => 2, 'team' => 'red'),
    ]);
}

function collection_throws(
    (function(): mixed) $work,
    classname<\Throwable> $class,
): bool {
    try {
        $work();
    } catch (\Throwable $error) {
        return \get_class($error) === $class || \is_subclass_of($error, $class);
    }
    return false;
}

function collection_construction(): void {
    $numbers = Collection::make(vec[1, 2, 3]);
    invariant(
        $numbers->all() === dict[0 => 1, 1 => 2, 2 => 3] &&
            $numbers->count() === 3 &&
            $numbers->toBase()->all() === $numbers->all() &&
            $numbers->collect()->all() === $numbers->all(),
        'make, all, count, toBase and collect',
    );
    invariant(
        Collection::wrap(5)->all() === dict[0 => 5] &&
            Collection::wrap(vec[1, 2])->all() === dict[0 => 1, 1 => 2] &&
            Collection::wrap($numbers)->all() ===
                dict[0 => 1, 1 => 2, 2 => 3] &&
            Collection::unwrap($numbers) === $numbers->all() &&
            Collection::unwrap(4) === 4,
        'wrap and unwrap',
    );
    invariant(
        Collection::empty<int, int>()->isEmpty() &&
            !$numbers->isEmpty() &&
            $numbers->isNotEmpty(),
        'empty, isEmpty and isNotEmpty',
    );
    invariant(
        Collection::times(3, $n ==> $n * 10)->all() ===
            dict[0 => 10, 1 => 20, 2 => 30] &&
            Collection::times(0, $n ==> $n)->isEmpty() &&
            Collection::range(2, 4)->all() === dict[0 => 2, 1 => 3, 2 => 4] &&
            Collection::range(2, 6, 2)->all() === dict[0 => 2, 1 => 4, 2 => 6],
        'times and range',
    );
    invariant(
        Collection::fromJson('{"a":1,"b":[2]}')->all() ===
            dict['a' => 1, 'b' => vec[2]] ||
            Collection::fromJson('{"a":1,"b":[2]}', 512, 0)->count() === 2,
        'fromJson',
    );
    invariant(
        collection_throws(
            () ==> Collection::fromJson('{bad'),
            \UnexpectedValueException::class,
        ),
        'fromJson rejects invalid JSON',
    );
    invariant(
        $numbers->keys()->all() === dict[0 => 0, 1 => 1, 2 => 2] &&
            Collection::make(dict['a' => 1])->values()->all() === dict[0 => 1],
        'keys and values',
    );
    $seen = vec[];
    foreach ($numbers as $value)
        $seen[] = $value;
    invariant($seen === vec[1, 2, 3], 'getIterator');
}

function collection_aggregates(): void {
    $numbers = Collection::make(vec[4, 1, 3, 1, 2]);
    $rows = collection_rows();
    invariant(
        $numbers->sum() === 11 &&
            $rows->sum($row ==> $row['score']) === 6 &&
            $numbers->avg() === 2.2 &&
            $rows->average($row ==> $row['score']) === 2.0 &&
            $numbers->min() === 1 &&
            $numbers->max() === 4 &&
            $rows->max($row ==> $row['score']) === 3 &&
            $rows->min($row ==> $row['score']) === 1,
        'sum, avg, average, min and max',
    );
    invariant(
        $numbers->median() === 2 &&
            Collection::make(vec[1, 2, 3, 4])->median() === 2.5 &&
            $rows->median($row ==> $row['score']) === 2 &&
            Collection::empty<int, int>()->median() is null,
        'median',
    );
    invariant(
        $numbers->mode() === vec[1] &&
            $rows->mode($row ==> $row['team']) === vec['red'] &&
            Collection::empty<int, int>()->mode() is null,
        'mode',
    );
    invariant(
        $numbers->percentage(($n, $_) ==> $n > 1) === 60.0 &&
            $numbers->percentage(($n, $_) ==> $n === 1, 1) === 40.0 &&
            Collection::empty<int, int>()->percentage(($_, $_) ==> true)
                is null,
        'percentage',
    );
    invariant(
        $numbers->countBy()->all() === dict[4 => 1, 1 => 2, 3 => 1, 2 => 1] &&
            $rows->countBy(($row, $_) ==> $row['team'])->all() ===
                dict['red' => 2, 'blue' => 1],
        'countBy',
    );
}

function collection_lookup(): void {
    $letters = Collection::make(dict['a' => 1, 'b' => 2, 'c' => 3]);
    invariant(
        $letters->get('b') === 2 &&
            $letters->get('z') is null &&
            $letters->get('z', 9) === 9 &&
            $letters->has('a', 'b') &&
            !$letters->has('a', 'z') &&
            $letters->hasAny('z', 'c') &&
            !$letters->hasAny('y', 'z'),
        'get, has and hasAny',
    );
    $cache = Collection::make(dict['a' => 1]);
    invariant(
        $cache->getOrPut('a', () ==> 5) === 1 &&
            $cache->getOrPut('b', () ==> 5) === 5 &&
            $cache->get('b') === 5,
        'getOrPut',
    );
    invariant(
        $letters->first() === 1 &&
            $letters->first(($v, $_) ==> $v > 1) === 2 &&
            $letters->first(($v, $_) ==> $v > 5, 0) === 0 &&
            $letters->last() === 3 &&
            $letters->last(($v, $_) ==> $v < 3) === 2 &&
            $letters->last(($v, $_) ==> $v > 5, 0) === 0,
        'first and last',
    );
    $rows = collection_rows();
    invariant(
        ($rows->firstWhere($row ==> $row['team'], 'red') as nonnull)['name'] ===
            'ada' &&
            (
                $rows->firstWhere($row ==> $row['score'], 1, '>') as nonnull
            )['name'] ===
                'ada' &&
            $rows->firstWhere($row ==> $row['team'], 'green') is null,
        'firstWhere',
    );
    invariant(
        $letters->firstOrFail(($v, $_) ==> $v === 2) === 2 &&
            collection_throws(
                () ==> $letters->firstOrFail(($v, $_) ==> $v > 9),
                ItemNotFoundException::class,
            ),
        'firstOrFail',
    );
    invariant(
        $letters->sole(($v, $_) ==> $v === 3) === 3 &&
            Collection::make(vec[7])->sole() === 7 &&
            collection_throws(
                () ==> $letters->sole(),
                MultipleItemsFoundException::class,
            ) &&
            collection_throws(
                () ==> $letters->sole(($v, $_) ==> $v > 9),
                ItemNotFoundException::class,
            ),
        'sole',
    );
    $multiple = new MultipleItemsFoundException(3);
    invariant(
        $multiple->getCount() === 3 &&
            $multiple->getMessage() === '3 items were found.',
        'MultipleItemsFoundException',
    );
    invariant(
        $letters->hasSole(($v, $_) ==> $v === 1) &&
            !$letters->hasSole() &&
            $letters->hasMany() &&
            !$letters->hasMany(($v, $_) ==> $v === 1) &&
            Collection::make(vec[1])->containsOneItem() &&
            $letters->containsOneItem(($v, $_) ==> $v === 2) &&
            $letters->containsManyItems() &&
            !$letters->containsManyItems(($v, $_) ==> $v > 2),
        'hasSole, hasMany, containsOneItem and containsManyItems',
    );
    invariant(
        $rows->value($row ==> $row['name']) === 'ada' &&
            Collection::empty<int, CollectionRow>()->value(
                $row ==> $row['name'],
                'x',
            ) ===
                'x',
        'value',
    );
    invariant(
        $letters->search(2) === 'b' &&
            $letters->search('2') === 'b' &&
            $letters->search('2', true) is null &&
            $letters->searchUsing(($v, $_) ==> $v > 2) === 'c' &&
            $letters->searchUsing(($v, $_) ==> $v > 5) is null,
        'search and searchUsing',
    );
    invariant(
        $letters->before(2) === 1 &&
            $letters->before(1) is null &&
            $letters->before('2', true) is null &&
            $letters->after(2) === 3 &&
            $letters->after(3) is null &&
            $letters->after('2', true) is null,
        'before and after',
    );
}

function collection_membership(): void {
    $numbers = Collection::make(vec[1, 2, 3]);
    invariant(
        $numbers->contains(2) &&
            $numbers->contains('2') &&
            !$numbers->containsStrict('2') &&
            $numbers->containsStrict(2) &&
            $numbers->doesntContain(5) &&
            $numbers->doesntContainStrict('1') &&
            $numbers->some(($v, $_) ==> $v > 2) &&
            !$numbers->some(($v, $_) ==> $v > 3) &&
            $numbers->every(($v, $_) ==> $v > 0) &&
            !$numbers->every(($v, $_) ==> $v > 1),
        'contains, some and every',
    );
}

function collection_filtering(): void {
    $rows = collection_rows();
    $names = (Collection<int, CollectionRow> $rows) ==>
        vec($rows->map(($row, $_) ==> $row['name'])->all());
    invariant(
        Collection::make(vec[0, 1, '', 'a', null])->filter()->all() ===
            dict[1 => 1, 3 => 'a'] &&
            $names($rows->filter(($row, $_) ==> $row['score'] > 1)) ===
                vec['ada', 'cy'] &&
            $names($rows->reject(($row, $_) ==> $row['score'] > 1)) ===
                vec['bob'],
        'filter and reject',
    );
    invariant(
        $names($rows->where($row ==> $row['team'], 'red')) ===
            vec['ada', 'cy'] &&
            $names($rows->where($row ==> $row['score'], 2, '>=')) ===
                vec['ada', 'cy'] &&
            $names($rows->where($row ==> $row['score'], 2, '<')) ===
                vec['bob'] &&
            $names($rows->where($row ==> $row['score'], 3, '<=')) ===
                vec['ada', 'bob', 'cy'] &&
            $names($rows->where($row ==> $row['score'], 2, '>')) ===
                vec['ada'] &&
            $names($rows->where($row ==> $row['team'], 'red', '!=')) ===
                vec['bob'] &&
            $names($rows->where($row ==> $row['score'], 1, '!==')) ===
                vec['ada', 'cy'] &&
            $names($rows->where($row ==> $row['score'], '1')) === vec['bob'] &&
            $names($rows->whereStrict($row ==> $row['score'], '1')) === vec[],
        'where and whereStrict',
    );
    $sparse = Collection::make(vec[1, null, 3]);
    invariant(
        $sparse->whereNull()->all() === dict[1 => null] &&
            $sparse->whereNotNull()->all() === dict[0 => 1, 2 => 3] &&
            $rows->whereNull($row ==> $row['name'])->isEmpty() &&
            $rows->whereNotNull($row ==> $row['name'])->count() === 3,
        'whereNull and whereNotNull',
    );
    invariant(
        $names($rows->whereIn($row ==> $row['score'], vec['1', 3])) ===
            vec['ada', 'bob'] &&
            $names(
                $rows->whereInStrict($row ==> $row['score'], vec['1', 3]),
            ) ===
                vec['ada'] &&
            $names($rows->whereNotIn($row ==> $row['score'], vec[1])) ===
                vec['ada', 'cy'] &&
            $names(
                $rows->whereNotInStrict($row ==> $row['score'], vec['1']),
            ) ===
                vec['ada', 'bob', 'cy'],
        'whereIn and whereNotIn',
    );
    invariant(
        $names($rows->whereBetween($row ==> $row['score'], vec[2, 3])) ===
            vec['ada', 'cy'] &&
            $names(
                $rows->whereNotBetween($row ==> $row['score'], vec[2, 3]),
            ) ===
                vec['bob'],
        'whereBetween and whereNotBetween',
    );
    $mixed =
        Collection::make(vec[new \Exception('a'), new \RuntimeException('b')]);
    invariant(
        $mixed->whereInstanceOf(nameof \RuntimeException)->count() === 1,
        'whereInstanceOf',
    );
    $letters = Collection::make(dict['a' => 1, 'b' => 2, 'c' => 3]);
    invariant(
        $letters->except(vec['a'])->all() === dict['b' => 2, 'c' => 3] &&
            $letters->only(vec['a', 'c'])->all() === dict['a' => 1, 'c' => 3],
        'except and only',
    );
    invariant(
        Collection::make(vec[dict['a' => 1, 'b' => 2], dict['a' => 3]])
            ->select(vec['a'])
            ->all() ===
            dict[0 => dict['a' => 1], 1 => dict['a' => 3]],
        'select',
    );
    invariant(
        Collection::make(vec[1, '1', 2, 2])->unique()->all() ===
            dict[0 => 1, 2 => 2] &&
            Collection::make(vec[1, '1', 2])->uniqueStrict(($v, $_) ==> $v)
                ->all() ===
                dict[0 => 1, 1 => '1', 2 => 2] &&
            $names($rows->unique(($row, $_) ==> $row['team'])) ===
                vec['ada', 'bob'],
        'unique and uniqueStrict',
    );
    invariant(
        Collection::make(vec[1, '1', 2, 2])->duplicates()->all() ===
            dict[1 => '1', 3 => 2] &&
            Collection::make(vec[1, '1', 1])->duplicatesStrict($v ==> $v)
                ->all() ===
                dict[2 => 1] &&
            $rows->duplicates($row ==> $row['team'])->values()->all() ===
                dict[0 => 'red'],
        'duplicates and duplicatesStrict',
    );
}

function collection_sets(): void {
    $numbers = Collection::make(vec[1, 2, 3, 4]);
    $compare = (int $a, int $b) ==> $a - $b;
    $keys = (arraykey $a, arraykey $b) ==> Str\compare((string)$a, (string)$b);
    invariant(
        $numbers->diff(vec[2, 4])->all() === dict[0 => 1, 2 => 3] &&
            $numbers->diffUsing(vec[1], $compare)->count() === 3 &&
            $numbers->intersect(vec[2, 4, 6])->all() === dict[1 => 2, 3 => 4] &&
            $numbers->intersectUsing(vec[3], $compare)->all() === dict[2 => 3],
        'diff and intersect',
    );
    $letters = Collection::make(dict['a' => 1, 'b' => 2, 'c' => 3]);
    invariant(
        $letters->diffAssoc(dict['a' => 1, 'b' => 5])->all() ===
            dict['b' => 2, 'c' => 3] &&
            $letters->diffAssocUsing(dict['a' => 1], $keys)->count() === 2 &&
            $letters->diffKeys(dict['a' => 0])->all() ===
                dict['b' => 2, 'c' => 3] &&
            $letters->diffKeysUsing(dict['b' => 0], $keys)->count() === 2 &&
            $letters->intersectAssoc(dict['a' => 1, 'b' => 5])->all() ===
                dict['a' => 1] &&
            $letters->intersectAssocUsing(dict['c' => 3], $keys)->all() ===
                dict['c' => 3] &&
            $letters->intersectByKeys(dict['a' => 0, 'c' => 0])->all() ===
                dict['a' => 1, 'c' => 3],
        'associative diff and intersect',
    );
    invariant(
        Collection::make(dict[0 => 'x', 'k' => 'y'])
            ->merge(dict[0 => 'z', 'k' => 'w'])
            ->all() ===
            dict[0 => 'x', 'k' => 'w', 1 => 'z'] &&
            Collection::make(dict['a' => vec[1]])
                ->mergeRecursive(dict['a' => vec[2], 'b' => 3])
                ->all() ===
                dict['a' => dict[0 => 1, 1 => 2], 'b' => 3],
        'merge and mergeRecursive',
    );
    invariant(
        $letters->union(dict['a' => 9, 'd' => 4])->all() ===
            dict['a' => 1, 'b' => 2, 'c' => 3, 'd' => 4] &&
            $letters->replace(dict['a' => 9])->get('a') === 9 &&
            Collection::make(dict['a' => dict['x' => 1, 'y' => 2]])
                ->replaceRecursive(dict['a' => dict['y' => 3]])
                ->all() ===
                dict['a' => dict['x' => 1, 'y' => 3]],
        'union, replace and replaceRecursive',
    );
    invariant(
        Collection::make(vec['a', 'b'])->combine(vec[1, 2])->all() ===
            dict['a' => 1, 'b' => 2],
        'combine',
    );
    invariant(
        Collection::make(vec[1, 2])->crossJoin(vec[3, 4])->all() ===
            dict[
                0 => vec[1, 3],
                1 => vec[1, 4],
                2 => vec[2, 3],
                3 => vec[2, 4],
            ] &&
            Collection::make(vec[1, 2])->zip(vec['a'])->all() ===
                dict[0 => vec[1, 'a'], 1 => vec[2, null]],
        'crossJoin and zip',
    );
}

function collection_shape(): void {
    $nested = Collection::make(vec[vec[1, 2], vec[3]]);
    invariant(
        $nested->collapse()->all() === dict[0 => 1, 1 => 2, 2 => 3] &&
            Collection::make(vec[dict['a' => 1], dict['b' => 2]])
                ->collapseWithKeys()
                ->all() ===
                dict['a' => 1, 'b' => 2],
        'collapse and collapseWithKeys',
    );
    $deep = Collection::make(vec[1, vec[2, vec[3]]]);
    invariant(
        $deep->flatten()->all() === dict[0 => 1, 1 => 2, 2 => 3] &&
            $deep->flatten(1)->all() === dict[0 => 1, 1 => 2, 2 => vec[3]],
        'flatten',
    );
    $letters = Collection::make(dict['a' => 1, 'b' => 2]);
    invariant(
        $letters->flip()->all() === dict[1 => 'a', 2 => 'b'] &&
            $letters->reverse()->all() === dict['b' => 2, 'a' => 1],
        'flip and reverse',
    );
    $numbers = Collection::make(vec[1, 2, 3]);
    invariant(
        C\count($numbers->shuffle()->all()) === 3 &&
            $numbers->contains($numbers->random()),
        'shuffle and random',
    );
    invariant(
        $numbers->pad(5, 0)->all() ===
            dict[0 => 1, 1 => 2, 2 => 3, 3 => 0, 4 => 0] &&
            $numbers->pad(-4, 0)->all() ===
                dict[0 => 0, 1 => 1, 2 => 2, 3 => 3] &&
            $numbers->pad(2, 0)->count() === 3 &&
            Collection::make(vec[1])->multiply(3)->all() ===
                dict[0 => 1, 1 => 1, 2 => 1],
        'pad and multiply',
    );
    invariant(
        Collection::make(dict['a' => dict['b' => 1, 'c' => 2]])->dot()
            ->all() ===
            dict['a.b' => 1, 'a.c' => 2] &&
            Collection::make(dict['a.b' => 1, 'a.c' => 2])->undot()->all() ===
                dict['a' => dict['b' => 1, 'c' => 2]],
        'dot and undot',
    );
}

function collection_slicing(): void {
    $numbers = Collection::make(vec[1, 2, 3, 4, 5]);
    invariant(
        $numbers->slice(3)->all() === dict[3 => 4, 4 => 5] &&
            $numbers->slice(1, 2)->all() === dict[1 => 2, 2 => 3] &&
            $numbers->slice(-2)->all() === dict[3 => 4, 4 => 5] &&
            $numbers->skip(4)->all() === dict[4 => 5] &&
            $numbers->take(2)->all() === dict[0 => 1, 1 => 2] &&
            $numbers->take(-1)->all() === dict[4 => 5],
        'slice, skip and take',
    );
    invariant(
        $numbers->skipUntil(($v, $_) ==> $v > 3)->all() ===
            dict[3 => 4, 4 => 5] &&
            $numbers->skipWhile(($v, $_) ==> $v < 4)->all() ===
                dict[3 => 4, 4 => 5] &&
            $numbers->takeUntil(($v, $_) ==> $v > 2)->all() ===
                dict[0 => 1, 1 => 2] &&
            $numbers->takeWhile(($v, $_) ==> $v < 2)->all() === dict[0 => 1],
        'skipUntil, skipWhile, takeUntil and takeWhile',
    );
    invariant(
        $numbers->nth(2)->all() === dict[0 => 1, 1 => 3, 2 => 5] &&
            $numbers->nth(2, 1)->all() === dict[0 => 2, 1 => 4] &&
            collection_throws(
                () ==> $numbers->nth(0),
                \InvalidArgumentException::class,
            ) &&
            $numbers->forPage(2, 2)->all() === dict[2 => 3, 3 => 4],
        'nth and forPage',
    );
    $chunks = $numbers->chunk(2)->map(($chunk, $_) ==> $chunk->all())->all();
    $unkeyed = $numbers->chunk(2, false)
        ->map(($chunk, $_) ==> $chunk->all())
        ->all();
    invariant(
        $chunks ===
            dict[
                0 => dict[0 => 1, 1 => 2],
                1 => dict[2 => 3, 3 => 4],
                2 => dict[4 => 5],
            ] &&
            idx($unkeyed, 1) === dict[0 => 3, 1 => 4] &&
            $numbers->chunk(0)->isEmpty(),
        'chunk',
    );
    $runs = Collection::make(vec[1, 2, 4, 5, 7]);
    invariant(
        $runs->chunkWhile(($v, $_, $chunk) ==> $v === ($chunk->last() ?? 0) + 1)
            ->map(($chunk, $_) ==> vec($chunk->all()))
            ->all() ===
            dict[0 => vec[1, 2], 1 => vec[4, 5], 2 => vec[7]] &&
            Collection::make(vec['a', 'a', 'b'])
                ->chunkBy(($v, $_) ==> $v)
                ->count() ===
                2,
        'chunkWhile and chunkBy',
    );
    invariant(
        $numbers->sliding(3)->map(($w, $_) ==> vec($w->all()))->all() ===
            dict[0 => vec[1, 2, 3], 1 => vec[2, 3, 4], 2 => vec[3, 4, 5]] &&
            $numbers->sliding(2, 2)->count() === 2 &&
            collection_throws(
                () ==> $numbers->sliding(0),
                \InvalidArgumentException::class,
            ) &&
            collection_throws(
                () ==> $numbers->sliding(2, 0),
                \InvalidArgumentException::class,
            ),
        'sliding',
    );
    invariant(
        $numbers->split(2)->map(($g, $_) ==> vec($g->all()))->all() ===
            dict[0 => vec[1, 2, 3], 1 => vec[4, 5]] &&
            $numbers->splitIn(2)->count() === 2 &&
            collection_throws(
                () ==> $numbers->split(0),
                \InvalidArgumentException::class,
            ) &&
            collection_throws(
                () ==> $numbers->splitIn(0),
                \InvalidArgumentException::class,
            ),
        'split and splitIn',
    );
    $parts = $numbers->partition(($v, $_) ==> $v % 2 === 0)->all();
    invariant(
        idx($parts, 0)?->all() === dict[1 => 2, 3 => 4] &&
            idx($parts, 1)?->all() === dict[0 => 1, 2 => 3, 4 => 5],
        'partition',
    );
}

function collection_mapping(): void {
    $rows = collection_rows();
    invariant(
        $rows->map(($row, $_) ==> $row['score'])->all() ===
            dict[0 => 3, 1 => 1, 2 => 2] &&
            $rows->mapWithKeys(
                ($row, $_) ==> dict[$row['name'] => $row['score']],
            )
                ->all() ===
                dict['ada' => 3, 'bob' => 1, 'cy' => 2],
        'map and mapWithKeys',
    );
    invariant(
        $rows->mapToDictionary(($row, $_) ==> tuple($row['team'], $row['name']))
            ->all() ===
            dict['red' => vec['ada', 'cy'], 'blue' => vec['bob']] &&
            $rows->mapToGroups(($row, $_) ==> tuple($row['team'], $row['name']))
                ->get('red')
                ?->all() ===
                dict[0 => 'ada', 1 => 'cy'],
        'mapToDictionary and mapToGroups',
    );
    invariant(
        Collection::make(vec[vec[1, 2], vec[3, 4]])
            ->mapSpread((mixed ...$args) ==> (int)$args[0] + (int)$args[1])
            ->all() ===
            dict[0 => 3, 1 => 7] &&
            Collection::make(vec[1, 2])->flatMap(($v, $_) ==> vec[$v, $v])
                ->all() ===
                dict[0 => 1, 1 => 1, 2 => 2, 3 => 2],
        'mapSpread and flatMap',
    );
    invariant(
        $rows->pluck($row ==> $row['name'])->all() ===
            dict[0 => 'ada', 1 => 'bob', 2 => 'cy'] &&
            $rows->pluck($row ==> $row['score'], $row ==> $row['name'])
                ->all() ===
                dict['ada' => 3, 'bob' => 1, 'cy' => 2] &&
            $rows->keyBy(($row, $_) ==> $row['name'])->has('bob'),
        'pluck and keyBy',
    );
    $groups = $rows->groupBy(($row, $_) ==> $row['team']);
    invariant(
        $groups->get('red')?->count() === 2 &&
            (
                $rows->groupBy(($row, $_) ==> $row['team'], true)
                    ->get('red') as nonnull
            )
                ->keys()
                ->all() ===
                dict[0 => 0, 1 => 2],
        'groupBy',
    );
    invariant(
        Collection::make(vec[1, 2])->transform(($v, $_) ==> $v * 2)->all() ===
            dict[0 => 2, 1 => 4],
        'transform',
    );
}

function collection_iteration(): void {
    $numbers = Collection::make(vec[1, 2, 3]);
    $seen = new \HH\Lib\Ref(vec[]);
    $numbers->each(($v, $_) ==> {
        $seen->value[] = $v;
        return $v < 2 ? null : false;
    })
        ->dump()
        ->count();
    invariant($seen->value === vec[1, 2], 'each stops at false');
    $pairs = new \HH\Lib\Ref(vec[]);
    Collection::make(vec[vec['a', 1], vec['b', 2]])
        ->eachSpread((mixed ...$args) ==> {
            $pairs->value[] = (string)$args[0];
            return null;
        })
        ->ensure(vec['vec'])
        ->tap($c ==> $c->count())
        ->count();
    invariant($pairs->value === vec['a', 'b'], 'eachSpread');
    invariant(
        collection_throws(
            () ==> $numbers->ensure(vec['string']),
            \UnexpectedValueException::class,
        ) &&
            $numbers->ensure(vec['int'])->count() === 3,
        'ensure',
    );
    invariant(
        $numbers->reduce(($carry, $v, $_) ==> $carry + $v, 0) === 6 &&
            $numbers->reduceWithKeys(($carry, $_, $k) ==> $carry + $k, 0) === 3,
        'reduce and reduceWithKeys',
    );
    $total = $numbers->reduceInto(
        new \HH\Lib\Ref(0),
        ($ref, $v, $_) ==> {
            $ref->value += $v;
            return null;
        },
    );
    invariant($total->value === 6, 'reduceInto');
    invariant(
        $numbers->reduceSpread(
            (mixed ...$args) ==> vec[
                (int)$args[0] + (int)$args[2],
                (int)$args[1] * (int)$args[2],
            ],
            0,
            1,
        ) ===
            vec[6, 6],
        'reduceSpread',
    );
    invariant(
        $numbers->pipe($c ==> $c->sum()) === 6 &&
            $numbers->pipeThrough(vec[
                $c ==> ($c as Collection<_, _>)->count(),
                $n ==> (int)$n * 2,
            ]) ===
                6,
        'pipe and pipeThrough',
    );
    $log = new \HH\Lib\Ref(vec[]);
    Collection::empty<int, int>()
        ->whenEmpty($_ ==> {
            $log->value[] = 'empty';
        })
        ->whenNotEmpty(
            $_ ==> {
                $log->value[] = 'never';
            },
            $_ ==> {
                $log->value[] = 'otherwise';
            },
        )
        ->unlessEmpty(
            $_ ==> {
                $log->value[] = 'never';
            },
            $_ ==> {
                $log->value[] = 'unlessEmpty';
            },
        )
        ->unlessNotEmpty(
            $_ ==> {
                $log->value[] = 'unlessNotEmpty';
            },
            $_ ==> {
                $log->value[] = 'never';
            },
        )
        ->count();
    $numbers->whenEmpty($_ ==> {}, $_ ==> {
        $log->value[] = 'default';
    });
    invariant(
        $log->value ===
            vec[
                'empty',
                'otherwise',
                'unlessEmpty',
                'unlessNotEmpty',
                'default',
            ],
        'whenEmpty and friends',
    );
}

function collection_ordering(): void {
    $numbers = Collection::make(vec[3, 1, 2]);
    invariant(
        $numbers->sort()->all() === dict[1 => 1, 2 => 2, 0 => 3] &&
            $numbers->sort(($a, $b) ==> $b - $a)->all() ===
                dict[0 => 3, 2 => 2, 1 => 1] &&
            vec($numbers->sortDesc()->all()) === vec[3, 2, 1],
        'sort and sortDesc',
    );
    $rows = collection_rows();
    invariant(
        vec(
            $rows->sortBy(($row, $_) ==> $row['score'])
                ->pluck($row ==> $row['name'])
                ->all(),
        ) ===
            vec['bob', 'cy', 'ada'] &&
            vec(
                $rows->sortByDesc(($row, $_) ==> $row['name'])
                    ->pluck($row ==> $row['name'])
                    ->all(),
            ) ===
                vec['cy', 'bob', 'ada'],
        'sortBy and sortByDesc',
    );
    $letters = Collection::make(dict['b' => 1, 'a' => 2, 'c' => 3]);
    invariant(
        vec($letters->sortKeys()->keys()->all()) === vec['a', 'b', 'c'] &&
            vec($letters->sortKeysDesc()->keys()->all()) ===
                vec['c', 'b', 'a'] &&
            vec(
                $letters->sortKeysUsing(($a, $b) ==> Str\compare($b, $a))
                    ->keys()
                    ->all(),
            ) ===
                vec['c', 'b', 'a'],
        'sortKeys, sortKeysDesc and sortKeysUsing',
    );
}

function collection_mutation(): void {
    $numbers = Collection::make(vec[1]);
    $numbers->push(2, 3)->add(4)->prepend(0)->unshift(-1)->count();
    invariant(
        $numbers->all() ===
            dict[0 => -1, 1 => 0, 2 => 1, 3 => 2, 4 => 3, 5 => 4],
        'push, add, prepend and unshift',
    );
    invariant(
        Collection::make(dict[5 => 'a'])->prepend('b', 9)->all() ===
            dict[9 => 'b', 5 => 'a'],
        'prepend with a key',
    );
    invariant(
        Collection::make(dict['a' => 1])->concat(vec[2])->all() ===
            dict['a' => 1, 0 => 2],
        'concat',
    );
    $letters = Collection::make(dict['a' => 1, 'b' => 2, 'c' => 3]);
    $letters->put('d', 4)->forget('a', 'b')->count();
    invariant(
        $letters->all() === dict['c' => 3, 'd' => 4] &&
            $letters->pull('c') === 3 &&
            $letters->pull('z', 0) === 0 &&
            $letters->all() === dict['d' => 4],
        'put, forget and pull',
    );
    $stack = Collection::make(vec[1, 2, 3]);
    invariant(
        $stack->pop() === 3 &&
            $stack->shift() === 1 &&
            $stack->all() === dict[1 => 2] &&
            Collection::empty<int, int>()->pop() is null &&
            Collection::empty<int, int>()->shift() is null,
        'pop and shift',
    );
    $spliced = Collection::make(vec[1, 2, 3, 4]);
    invariant(
        $spliced->splice(1, 2, vec[9])->all() === dict[0 => 2, 1 => 3] &&
            $spliced->all() === dict[0 => 1, 1 => 9, 2 => 4] &&
            $spliced->splice(-1)->all() === dict[0 => 4],
        'splice',
    );
    $access = Collection::make(dict['a' => 1]);
    $access->offsetSet('b', 2);
    invariant(
        $access->offsetExists('b') && $access->offsetGet('b') === 2,
        'offsetSet, offsetExists and offsetGet',
    );
    $access->offsetUnset('a');
    invariant(!$access->offsetExists('a'), 'offsetUnset');
}

function collection_output(): void {
    $rows = collection_rows();
    invariant(
        Collection::make(vec[1, 2, 3])->implode(', ') === '1, 2, 3' &&
            $rows->implode('/', ($row, $_) ==> $row['name']) === 'ada/bob/cy' &&
            Collection::make(vec['a', 'b', 'c'])->join(', ', ' and ') ===
                'a, b and c' &&
            Collection::make(vec['a'])->join(', ', ' and ') === 'a' &&
            Collection::empty<int, string>()->join(', ', ' and ') === '' &&
            Collection::make(vec['a', 'b'])->join('-') === 'a-b',
        'implode and join',
    );
    $nested = Collection::make(dict['inner' => Collection::make(vec[1])]);
    invariant(
        $nested->toArray() === dict['inner' => dict[0 => 1]] &&
            $nested->toJson() === '{"inner":[1]}' &&
            Str\contains(
                $nested->toPrettyJson(\JSON_UNESCAPED_SLASHES),
                "\n",
            ) &&
            $nested->jsonSerialize() is dict<_, _>,
        'toArray, toJson and jsonSerialize',
    );
    $html = Collection::make(vec['<b>']);
    invariant(
        $html->__toString() === '["<b>"]' &&
            $html->escapeWhenCastingToString(true)->__toString() ===
                '[&quot;&lt;b&gt;&quot;]',
        '__toString and escapeWhenCastingToString',
    );
}

<<__EntryPoint>>
function collection_test(): void {
    collection_construction();
    collection_aggregates();
    collection_lookup();
    collection_membership();
    collection_filtering();
    collection_sets();
    collection_shape();
    collection_slicing();
    collection_mapping();
    collection_iteration();
    collection_ordering();
    collection_mutation();
    collection_output();
    echo "Collection passed\n";
}
