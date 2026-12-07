namespace Hacklar\Test;

use namespace HH\Lib\C;
use type HH\Lib\Ref;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\{Connection, MultipleColumnsSelectedException};
use type Hacklar\Sql;

<<__EntryPoint>>
async function database_connection_tests(): Awaitable<void> {
    $db = await SQLiteConnector::connect(':memory:');
    try {
        await connection_queries($db);
        await connection_logging($db);
        await connection_transactions($db);
    } finally {
        await $db->close();
    }
    echo "Database connection passed\n";
}

async function connection_queries(Connection $db): Awaitable<void> {
    invariant(
        await $db->statement(
            Sql::raw('CREATE TABLE notes (id INTEGER PRIMARY KEY, body TEXT)'),
        ),
        'statement',
    );
    $inserted = await $db->insert(
        Sql::raw('INSERT INTO notes (id, body) VALUES (1, ')
            ->then(Sql::value('one'))
            ->then(Sql::raw('), (2, '))
            ->then(Sql::value('two'))
            ->then(Sql::raw(')')),
    );
    $rows =
        await $db->select(Sql::raw('SELECT id, body FROM notes ORDER BY id'));
    $written =
        await $db->selectFromWriteConnection(Sql::raw('SELECT id FROM notes'));
    $first =
        await $db->selectOne(Sql::raw('SELECT body FROM notes WHERE id = 1'));
    $missing =
        await $db->selectOne(Sql::raw('SELECT body FROM notes WHERE id = 9'));
    $count = await $db->scalar(Sql::raw('SELECT COUNT(*) FROM notes'));
    $none = await $db->scalar(Sql::raw('SELECT body FROM notes WHERE id = 9'));
    $updated = await $db->update(
        Sql::raw('UPDATE notes SET body = ')
            ->then(Sql::value('uno'))
            ->then(Sql::raw(' WHERE id = 1')),
    );
    $affected =
        await $db->affectingStatement(Sql::raw('UPDATE notes SET body = body'));
    $deleted = await $db->delete(Sql::raw('DELETE FROM notes WHERE id = 2'));
    $raw = await $db->unprepared(Sql::raw('DELETE FROM notes WHERE id = 3'));
    $multiple = false;
    try {
        await $db->scalar(Sql::raw('SELECT id, body FROM notes'));
    } catch (MultipleColumnsSelectedException $_) {
        $multiple = true;
    }
    invariant(
        $inserted &&
            C\count($rows) === 2 &&
            ($rows[1]['body'] ?? null) === 'two' &&
            C\count($written) === 2 &&
            ($first['body'] ?? null) === 'one' &&
            $missing is null &&
            (int)$count === 2 &&
            $none is null &&
            $updated === 1 &&
            $affected === 2 &&
            $deleted === 1 &&
            $raw &&
            $multiple &&
            $db->getDriverName() === 'sqlite',
        'Connection query helpers run SQL and shape the results',
    );
}

async function connection_logging(Connection $db): Awaitable<void> {
    $heard = new Ref(vec[]);
    $slow = new Ref(0);
    $db->listen($entry ==> {
        $heard->value[] = $entry['query'];
    });
    $db->whenQueryingForLongerThan(-1.0, ($connection, $_entry) ==> {
        invariant($connection === $db, 'The handler receives the connection');
        $slow->value++;
    });
    $db->resetTotalQueryDuration();
    invariant(!$db->logging(), 'Logging starts disabled');
    $db->enableQueryLog();
    await $db->select(
        Sql::raw('SELECT body FROM notes WHERE id = ')->then(Sql::value(1)),
    );
    await $db->select(Sql::raw('SELECT 1'));
    $log = $db->getQueryLog();
    invariant(
        $db->logging() &&
            C\count($log) === 2 &&
            $log[0]['bindings'] === vec[1] &&
            $log[0]['time'] >= 0.0 &&
            $db->totalQueryDuration() >= 0.0 &&
            C\count($heard->value) === 2 &&
            $slow->value === 1,
        'Queries are logged, heard and timed',
    );
    $db->allowQueryDurationHandlersToRunAgain();
    $db->flushQueryLog();
    $db->disableQueryLog();
    await $db->select(Sql::raw('SELECT 2'));
    invariant(
        $db->getQueryLog() === vec[] && $slow->value === 2,
        'Flushing and disabling the log; handlers can run again',
    );

    $pretended = await $db->pretend(async $connection ==> {
        invariant($connection->pretending(), 'Pretending inside the callback');
        await $connection->statement(Sql::raw('DELETE FROM notes'));
    });
    $kept = await $db->scalar(Sql::raw('SELECT COUNT(*) FROM notes'));
    invariant(
        C\count($pretended) === 1 &&
            $pretended[0]['query'] === 'DELETE FROM notes' &&
            !$db->pretending() &&
            (int)$kept === 1,
        'pretend records statements without running them',
    );
}

async function connection_transactions(Connection $db): Awaitable<void> {
    $order = new Ref(vec[]);
    invariant($db->transactionLevel() === 0, 'No transaction yet');
    await $db->afterCommit(async () ==> {
        $order->value[] = 'immediate';
    });
    await $db->transaction(async $tx ==> {
        $outer = $db->transactionLevel();
        await $db->afterCommit(async () ==> {
            $order->value[] = 'committed';
        });
        $inner = await $tx->savepoint(async $_ ==> $db->transactionLevel());
        $order->value[] = 'body '.$outer.' '.$inner;
    });
    invariant(
        $order->value === vec['immediate', 'body 1 2', 'committed'],
        'afterCommit waits for the commit and transactionLevel counts savepoints',
    );
}
