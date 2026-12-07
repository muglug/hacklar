namespace Hacklar\Test;

use namespace App\Models;
use namespace HH\Lib\{C, SecureRandom, Vec};
use namespace Hacklar;
use type HH\Lib\Ref;

const string GROUP_ORIGIN = 'group-origin';
const string GROUP_DEFAULT_LANE = 'group-member-default';
const string GROUP_EXPLICIT_LANE = 'group-member-explicit';
const string GROUP_MEMBER_CONNECTION = 'group-members';

<<__EntryPoint>>
async function group_route_tests(): Awaitable<void> {
    $driver = \App\setting('LARA_GROUP_ROUTE_TRANSPORT', 'database');
    $mysql = \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    $db = await (
        $mysql
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::connect(
                ':memory:',
            )
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations($db->dialect()),
        );
        $routes = new \Hacklar\QueueConnections('database', GROUP_ORIGIN);
        switch ($driver) {
            case 'database':
                $routes->add(
                    GROUP_MEMBER_CONNECTION,
                    ($_db, $_lane, $_short) ==> null,
                    GROUP_DEFAULT_LANE,
                );
                break;
            case 'redis':
                $prefix = 'group-routes:'.
                    SecureRandom\string(12, '0123456789abcdef').
                    ':';
                $peer = \App\redis($prefix);
                $routes->add(
                    GROUP_MEMBER_CONNECTION,
                    ($_db, $lane, $_short) ==>
                        new \Illuminate\Queue\RedisQueue($peer, $lane),
                    GROUP_DEFAULT_LANE,
                );
                break;
            case 'sqs':
                $routes->add(
                    GROUP_MEMBER_CONNECTION,
                    ($scope, $lane, $short) ==>
                        \App\sqsTransport($scope, 'sqs', $lane, $short),
                    GROUP_DEFAULT_LANE,
                );
                break;
            default:
                invariant_violation('Unknown test transport %s', $driver);
        }
        await group_routing_contract($db, $routes);
        echo 'Job group routing passed with '.
            ($mysql ? 'MySQL' : 'SQLite').
            ' and '.
            $driver.
            " member queues\n";
    } finally {
        await $db->close();
    }
}

type GroupRouteCall = (string, string, string, int);

function group_route_entry(
    string $payload,
    ?string $connection = null,
    ?string $queue = null,
): Hacklar\GroupEntry {
    $entry = shape('name' => 'group.routes.record', 'payload' => $payload);
    if ($connection is nonnull) $entry['connection'] = $connection;
    if ($queue is nonnull) $entry['queue'] = $queue;
    return $entry;
}

async function group_routing_contract(
    \Illuminate\Database\Connection $db,
    \Hacklar\QueueConnections $routes,
): Awaitable<void> {
    $origin = $routes->open($db, 'database', GROUP_ORIGIN, null, true);
    $default = $routes->open($db, GROUP_MEMBER_CONNECTION, null, null, true);
    $explicit = $routes->open(
        $db,
        GROUP_MEMBER_CONNECTION,
        GROUP_EXPLICIT_LANE,
        null,
        true,
    );
    $seen = new Ref<vec<GroupRouteCall>>(vec[]);
    $fail = new Ref(false);
    $missing = new Hacklar\TypedJob(
        'group.routes.model',
        Models\Users::jobModel()->required(),
    );
    foreach (vec[$origin, $default, $explicit] as $worker) {
        $worker->manage(
            'group.routes.record',
            async ($attempt, $payload) ==> {
                $seen->value[] = tuple(
                    $payload,
                    $attempt->connection,
                    $attempt->queue,
                    $attempt->number,
                );
                if ($payload === 'retry' && $fail->value) {
                    throw new Hacklar\FailJob('Intentional routed failure');
                }
            },
            $_ ==> shape('tries' => 1),
        );
        $worker->manageTyped(
            $missing,
            async ($_attempt, $_row) ==> {
                invariant_violation(
                    'A routed missing model reached its handler',
                );
            },
            $_ ==> shape('fail_when_missing_models' => false),
        );
    }

    $groups = $origin->groups();
    $chainId = await $groups->dispatch(
        Hacklar\JobGroupMode::CHAIN,
        vec[
            group_route_entry('head'),
            group_route_entry('named-default', GROUP_MEMBER_CONNECTION),
            group_route_entry(
                'explicit',
                GROUP_MEMBER_CONNECTION,
                GROUP_EXPLICIT_LANE,
            ),
            group_route_entry('tail', 'database'),
        ],
        group_route_entry(
            'chain-then',
            GROUP_MEMBER_CONNECTION,
            GROUP_EXPLICIT_LANE,
        ),
        null,
        shape(
            'connection' => 'database',
            'queue' => GROUP_ORIGIN,
            'finally' => vec[group_route_entry('chain-finally')],
        ),
    );
    invariant(!await $default->workOne(), 'A chain stages only its head');
    invariant(await $origin->workOne(), 'The origin runs the head');
    invariant(
        !await $origin->workOne(),
        'The origin cannot claim a foreign lane',
    );
    invariant(
        !await $explicit->workOne(),
        'A sibling lane cannot claim the named default member',
    );
    invariant(
        await $default->workOne(),
        'A new connection without a lane uses its configured default',
    );
    invariant(
        !await $default->workOne(),
        'A default worker cannot run explicit lane members',
    );
    invariant(
        await $explicit->workOne(),
        'The third member runs on its explicit lane',
    );
    invariant(await $origin->workOne(), 'The chain returns to the origin');
    invariant(
        await $origin->workOne(),
        'The final callback defaults to the origin',
    );
    invariant(
        !await $origin->workOne(),
        'The explicit callback is routed away from the origin',
    );
    invariant(
        await $explicit->workOne(),
        'An explicit callback uses its stated lane',
    );
    invariant(
        $seen->value ===
            vec[
                tuple('head', 'database', GROUP_ORIGIN, 1),
                tuple(
                    'named-default',
                    GROUP_MEMBER_CONNECTION,
                    GROUP_DEFAULT_LANE,
                    1,
                ),
                tuple(
                    'explicit',
                    GROUP_MEMBER_CONNECTION,
                    GROUP_EXPLICIT_LANE,
                    1,
                ),
                tuple('tail', 'database', GROUP_ORIGIN, 1),
                tuple('chain-finally', 'database', GROUP_ORIGIN, 1),
                tuple(
                    'chain-then',
                    GROUP_MEMBER_CONNECTION,
                    GROUP_EXPLICIT_LANE,
                    1,
                ),
            ],
        'Chain members and callbacks run in the resolved routes',
    );
    $chain = (await $groups->progress($chainId)) as nonnull;
    invariant(
        $chain['finished'] && $chain['completed'] === 4,
        'The cross-route chain settles',
    );

    $seen->value = vec[];
    await group_routed_batch_retry($origin, $default, $explicit, $seen, $fail);

    $seen->value = vec[];
    $user = await created_worker_user($db, 85124, 'Routed group lookup');
    await $user->delete();
    $entry = $missing->entry($user);
    $entry['connection'] = GROUP_MEMBER_CONNECTION;
    $typedId = await $groups->dispatch(
        Hacklar\JobGroupMode::CHAIN,
        vec[$entry, group_route_entry('missing-tail')],
        group_route_entry('missing-then'),
        null,
        shape(
            'catch' => vec[group_route_entry('missing-catch')],
            'finally' => vec[group_route_entry('missing-finally')],
        ),
    );
    invariant(
        !await $origin->workOne(),
        'Missing model delivery stays on the named connection',
    );
    invariant(
        await $default->workOne(),
        'The routed worker acknowledges the missing model',
    );
    invariant(
        await $origin->workOne(),
        'The origin receives the final callback after the skip',
    );
    invariant(
        !await $origin->workOne(),
        'Missing-model skip suppresses chain tail, success, and catch jobs',
    );
    $typed = (await $groups->progress($typedId)) as nonnull;
    invariant(
        $typed['finished'] &&
            $typed['failed'] === 0 &&
            $typed['errors'] === 0 &&
            $seen->value ===
                vec[tuple('missing-finally', 'database', GROUP_ORIGIN, 1)],
        'A routed missing model closes the chain without a failure',
    );
}

async function group_routed_batch_retry(
    Hacklar\JobQueue $origin,
    Hacklar\JobQueue $default,
    Hacklar\JobQueue $explicit,
    Ref<vec<GroupRouteCall>> $seen,
    Ref<bool> $fail,
): Awaitable<void> {
    $fail->value = true;
    $groups = $origin->groups();
    $batchId = await $groups->dispatch(
        Hacklar\JobGroupMode::BATCH,
        vec[
            group_route_entry('retry'),
            group_route_entry('sibling', 'database'),
        ],
        group_route_entry('batch-then'),
        null,
        shape(
            'allow_failures' => true,
            'connection' => GROUP_MEMBER_CONNECTION,
            'queue' => GROUP_EXPLICIT_LANE,
            'catch' => vec[group_route_entry('batch-catch')],
            'finally' => vec[group_route_entry('batch-finally')],
        ),
    );
    invariant(
        await $origin->workOne(),
        'An explicit connection override uses its configured lane',
    );
    invariant(
        !await $origin->workOne(),
        'The origin cannot claim the other batch member',
    );
    invariant(
        !await $default->workOne(),
        'An inherited group lane overrides the connection default',
    );
    await expect_job_failure<Hacklar\FailJob>($explicit);
    $failure = (await $groups->progress($batchId)) as nonnull;
    invariant(
        $failure['finished'] &&
            $failure['failed'] === 1 &&
            $failure['completed'] === 1,
        'A routed failure settles the allowed-failure batch',
    );
    invariant(
        !await $explicit->workOne(),
        'The failing route cannot claim origin callbacks',
    );
    invariant(
        await $origin->workOne(),
        'The origin takes the first failure callback',
    );
    invariant(
        await $origin->workOne(),
        'The origin takes the second failure callback',
    );
    invariant(
        !await $origin->workOne(),
        'The initial settlement suppresses batch-then',
    );
    invariant(
        await $explicit->groups()->retryFailed($batchId) === 0,
        'Only the group origin can retry the batch',
    );
    $fail->value = false;
    invariant(
        await $groups->retryFailed($batchId) === 1,
        'Retry the failed member once',
    );
    invariant(
        !await $origin->workOne(),
        'Retry does not move work to the origin',
    );
    invariant(
        !await $default->workOne(),
        'Retry does not change the resolved lane',
    );
    invariant(
        await $explicit->workOne(),
        'The replacement delivery uses the persisted route',
    );
    invariant(
        !await $explicit->workOne(),
        'The replacement is unique and callbacks remain on the origin',
    );
    invariant(
        await $origin->workOne(),
        'The origin takes the first successful retry callback',
    );
    invariant(
        await $origin->workOne(),
        'The origin takes the second successful retry callback',
    );
    invariant(
        !await $origin->workOne(),
        'The completed sibling is not replayed',
    );
    $success = (await $groups->progress($batchId)) as nonnull;
    invariant(
        $success['finished'] &&
            $success['failed'] === 0 &&
            $success['completed'] === 2,
        'The routed batch settles successfully after retry',
    );
    invariant(
        C\count($seen->value) === 7 &&
            C\count(Vec\filter(
                $seen->value,
                $call ==> $call ===
                    tuple(
                        'retry',
                        GROUP_MEMBER_CONNECTION,
                        GROUP_EXPLICIT_LANE,
                        1,
                    ),
            )) ===
                2 &&
            C\count(Vec\filter(
                $seen->value,
                $call ==> $call ===
                    tuple('batch-finally', 'database', GROUP_ORIGIN, 1),
            )) ===
                2 &&
            C\contains(
                $seen->value,
                tuple('batch-catch', 'database', GROUP_ORIGIN, 1),
            ) &&
            C\contains(
                $seen->value,
                tuple('batch-then', 'database', GROUP_ORIGIN, 1),
            ) &&
            C\contains(
                $seen->value,
                tuple('sibling', 'database', GROUP_ORIGIN, 1),
            ),
        'Retried member gets a fresh attempt budget and callback multiplicities are correct',
    );
}
