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
    lottery_odds();
}

function lottery_odds(): void {
    $certain = \Illuminate\Support\Lottery::odds(1, 1)->wins();
    $never = \Illuminate\Support\Lottery::odds(0.0)->wins();
    $chosen = \Illuminate\Support\Lottery::odds(1, 2)
        ->winner(() ==> 'won')
        ->loser(() ==> 'lost');
    \Illuminate\Support\Lottery::fix(vec[true, false], ($_, $_) ==> false);
    $fixed = vec[$chosen->choose(), $chosen->choose()];
    $fallback = \Illuminate\Support\Lottery::odds(0, 1)->choose();
    \Illuminate\Support\Lottery::forceResultWithSequence(
        vec[false],
        ($_, $_) ==> true,
    );
    $sequenced = \Illuminate\Support\Lottery::odds(1, 2)->choose(2);
    \Illuminate\Support\Lottery::determineResultsNormally();
    $won = new \HH\Lib\Ref(false);
    \Illuminate\Support\Lottery::alwaysWin(() ==> {
        $won->value = \Illuminate\Support\Lottery::odds(0, 5)->wins();
    });
    \Illuminate\Support\Lottery::alwaysLose();
    $lost = \Illuminate\Support\Lottery::odds(5, 5)->wins();
    \Illuminate\Support\Lottery::alwaysLose(() ==> {});
    \Illuminate\Support\Lottery::setResultFactory(
        ($chances, $outOf) ==> $chances === 3 && $outOf === 4,
    );
    $factory = \Illuminate\Support\Lottery::odds(3, 4)->wins();
    \Illuminate\Support\Lottery::determineResultNormally();
    $invalid = false;
    try {
        \Illuminate\Support\Lottery::odds(2.0);
    } catch (\HH\InvariantException $_) {
        $invalid = true;
    }
    invariant(
        $certain &&
            !$never &&
            $fixed === vec['won', 'lost'] &&
            $fallback === false &&
            $sequenced === vec[false, true] &&
            $won->value &&
            !$lost &&
            $factory &&
            $invalid &&
            \Illuminate\Support\Lottery::odds(1, 1)->wins(),
        'Lottery odds, callbacks and forced results',
    );
}
