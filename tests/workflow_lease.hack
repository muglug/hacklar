namespace Hacklar\Test;

use namespace HH\Lib\SecureRandom;
use type HH\Lib\Ref;
use namespace Hacklar;

<<__EntryPoint>>
async function verify_workflow_leases(): Awaitable<void> {
    $mysql = \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    $db = await (
        $mysql
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::connect(
                ':memory:',
            )
    );
    try {
        if ($mysql) await temporary_workflow_tables($db);
        else
            await \Illuminate\Database\Migrations\Migrator::run(
                $db,
                \App\migrations(),
            );
        await workflow_lease_renewal_contract($db);
        await workflow_lease_handoff_contract($db);
        await workflow_lease_rollback_contract($db);
        echo "Workflow lease renewal, handoff, and checkpoint fencing passed\n";
    } finally {
        await $db->close();
    }
}

async function workflow_lease_renewal_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $id = 'lease-renewal';
    $lease = (await \Laravel\Workflow\WorkflowLease::acquire($db, $id, 2))
        as nonnull;
    try {
        await \HH\Asio\usleep(2300000);
        $owned = await $db->transaction(
            $tx ==> $lease->owns($tx),
            1,
            $db->dialect() === Hacklar\Dialect::SQLITE,
        );
        invariant(
            $owned,
            'Renewal keeps ownership past the initial two seconds',
        );
        invariant(
            await \Laravel\Workflow\WorkflowLease::acquire($db, $id, 2) is null,
            'A contender cannot take a renewed lease',
        );
    } finally {
        await $lease->release();
    }
    $new = (await \Laravel\Workflow\WorkflowLease::acquire($db, $id, 2))
        as nonnull;
    await $new->release();
}

function lease_expiry(string $id): Hacklar\Sql {
    return Hacklar\Sql::raw('UPDATE cache_locks SET expiration = 0 WHERE ')
        ->then(Hacklar\Sql::identifier('key'))
        ->then(Hacklar\Sql::raw(' = '))
        ->then(Hacklar\Sql::value('workflow:'.$id));
}

async function with_stale_lease(
    (function(): Awaitable<void>) $work,
): Awaitable<void> {
    try {
        await $work();
    } catch (\Laravel\Workflow\WorkflowLeaseLost $_) {
        return;
    }
    invariant_violation('Expected the obsolete workflow lease to be rejected');
}

async function workflow_lease_handoff_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $id = SecureRandom\string(48, '0123456789abcdef');
    await \Laravel\Workflow\WorkflowRuns::create(
        $db,
        $id,
        'lease-handoff',
        null,
        false,
    );
    $lease = (await \Laravel\Workflow\WorkflowLease::acquire($db, $id, 8))
        as nonnull;
    $successor = new Ref<?\Laravel\Workflow\WorkflowLease>(null);
    try {
        $original =
            new \Laravel\Workflow\Workflow($db, $id, true, 0, null, $lease);
        await with_stale_lease(async () ==> {
            await $original->externalStep('external write', async $_ ==> {
                await $db->execute(lease_expiry($id));
                $successor->value =
                    await \Laravel\Workflow\WorkflowLease::acquire($db, $id, 8);
                invariant(
                    $successor->value is nonnull,
                    'A new owner took the lease',
                );
                return 'obsolete result';
            });
        });
        $inbox = $original->inbox('messages');
        await with_stale_lease(
            () ==> $inbox->deliver('stale', 'obsolete message'),
        );
        await with_stale_lease(
            () ==> $original->attribute('stale', 'obsolete'),
        );
        await with_stale_lease(async () ==> {
            await $inbox->nextWithin(0);
        });
        $current = $successor->value as nonnull;
        await $lease->release();
        invariant(
            await $current->owns($db),
            'Old release preserves the new owner',
        );
        $replacement =
            new \Laravel\Workflow\Workflow($db, $id, true, 0, null, $current);
        $result = await $replacement->externalStep(
            'external write',
            async $_ ==> 'current result',
        );
        invariant(
            $result === 'current result',
            'Obsolete result was never saved',
        );
        $operator = new \Laravel\Workflow\Workflow($db, $id, true);
        await $operator->inbox('messages')
            ->deliver('operator', 'current message');
        invariant(
            await $replacement->inbox('messages')->next() === 'current message',
            'Stale message was fenced and standalone delivery still works',
        );
    } finally {
        await $lease->release();
        $current = $successor->value;
        if ($current is nonnull) await $current->release();
    }
}

async function workflow_lease_rollback_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $id = SecureRandom\string(48, '0123456789abcdef');
    await \Laravel\Workflow\WorkflowRuns::create(
        $db,
        $id,
        'lease-rollback',
        null,
        false,
    );
    $lease = (await \Laravel\Workflow\WorkflowLease::acquire($db, $id, 8))
        as nonnull;
    try {
        $flow = new \Laravel\Workflow\Workflow($db, $id, true, 0, null, $lease);
        await with_stale_lease(async () ==> {
            await $flow->step('transactional write', async $tx ==> {
                await \Laravel\Workflow\WorkflowRuns::attributes(
                    $tx,
                    $id,
                    dict['provisional' => 'should roll back'],
                );
                await $tx->execute(lease_expiry($id));
                return 'must not commit';
            });
        });
        $lookup = await $db->execute(
            Hacklar\Sql::raw(
                'SELECT label FROM lara_workflow_attributes WHERE run_id = ',
            )
                ->then(Hacklar\Sql::value($id)),
        );
        invariant(
            $lookup['rows'] === vec[],
            'A lease that expires inside the step rolls back its writes',
        );
    } finally {
        await $lease->release();
    }
}
