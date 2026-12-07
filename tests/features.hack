namespace Hacklar\Test;

use namespace Hacklar;

async function flags_contract(
    \Laravel\Feature\FeatureFlags $flags,
): Awaitable<void> {
    $paused = new \HH\Lib\Ref(false);
    $runs = new \HH\Lib\Ref(0);
    $flags->define(
        'theme',
        async $scope ==> {
            $runs->value++;
            return dict['color' => $scope];
        },
        $_ ==> $paused->value ? shape('value' => false) : null,
    );
    invariant($flags->names() === vec['theme'], 'Feature registry');
    invariant(
        (await $flags->value('theme', 'blue')) === dict['color' => 'blue'],
        'Resolved rich value',
    );
    invariant(
        (await $flags->enabled('theme', 'blue')) && $runs->value === 1,
        'Resolution persisted',
    );
    $paused->value = true;
    invariant(!(await $flags->enabled('theme', 'blue')), 'Before override');
    $paused->value = false;
    invariant(
        (await $flags->enabled('theme', 'blue')) && $runs->value === 1,
        'Stored value unmodified',
    );
    await $flags->put('theme', 0, 'blue');
    invariant(!(await $flags->enabled('theme', 'blue')), 'Zero value inactive');
    await $flags->forget('theme', 'blue');
    await $flags->put('theme', 'default');
    invariant(
        (await $flags->value('theme', 'blue')) === 'default',
        'Falls back to global after forgetting',
    );
}
<<__EntryPoint>>
async function feature_tests(): Awaitable<void> {
    await flags_contract(
        new \Laravel\Feature\FeatureFlags(
            null,
            new \Laravel\Feature\MemoryFeatureStore(),
        ),
    );
    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        await flags_contract(new \Laravel\Feature\FeatureFlags($db));
    } finally {
        await $db->close();
    }
    $lottery = new \Illuminate\Support\Lottery($max ==> $max);
    invariant(
        !$lottery->wins(1, 10) &&
            (new \Illuminate\Support\Lottery())->wins(1, 1),
        'Lottery odds',
    );
}
