namespace Hacklar\Test;

use namespace HH\Lib\C;
use type HH\Lib\Ref;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\{Connection, MultipleColumnsSelectedException};
use type Hacklar\Sql;

<<__EntryPoint>>
async function database_connection_tests(): Awaitable<void> {
    $db = await SQLiteConnector::open(':memory:');
    try {
        await connection_queries($db);
        await connection_logging($db);
        await connection_state($db);
        await validator_presence_checks($db);
        await connection_transactions($db);
    } finally {
        await $db->disconnect();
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
    $seen = new \HH\Lib\Ref(vec[]);
    $chained = $db->beforeExecuting(($sql, $connection) ==> {
        if ($connection === $db) $seen->value[] = $sql->text();
    });
    $duplicate = null;
    try {
        await $db->insert(
            Sql::raw('INSERT INTO notes (id, body) VALUES (1, \'again\')'),
        );
    } catch (\Throwable $error) {
        $duplicate = $error;
    }
    invariant(
        $chained === $db &&
            $duplicate is nonnull &&
            $duplicate
                is \Illuminate\Database\UniqueConstraintViolationException &&
            $seen->value ===
                vec['INSERT INTO notes (id, body) VALUES (1, \'again\')'] &&
            $db->getDriverTitle() === 'SQLite',
        'Connections run before-executing callbacks and spot unique violations',
    );
}

async function connection_logging(Connection $db): Awaitable<void> {
    $heard = new Ref(vec[]);
    $slow = new Ref(0);
    $db->listen($entry ==> {
        $heard->value[] = $entry->sql;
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

async function connection_state(Connection $db): Awaitable<void> {
    $db->forgetRecordModificationState();
    await $db->select(Sql::raw('SELECT 1'));
    $afterRead = $db->hasModifiedRecords();
    await $db->affectingStatement(
        Sql::raw('UPDATE notes SET body = body WHERE id = 99'),
    );
    $afterNoop = $db->hasModifiedRecords();
    await $db->pretend(async $connection ==> {
        await $connection->statement(Sql::raw('DELETE FROM notes'));
    });
    $afterPretend = $db->hasModifiedRecords();
    await $db->statement(Sql::raw('UPDATE notes SET body = body'));
    $afterWrite = $db->hasModifiedRecords();
    $db->recordsHaveBeenModified(false);
    invariant(
        !$afterRead &&
            !$afterNoop &&
            !$afterPretend &&
            $afterWrite &&
            $db->hasModifiedRecords() &&
            !$db->setRecordModificationState(false)->hasModifiedRecords(),
        'Writes that change rows mark the connection as modified',
    );

    $nullByte = false;
    try {
        $db->escape("a\0b");
    } catch (\RuntimeException $_) {
        $nullByte = true;
    }
    invariant(
        $db->escape(null) === 'null' &&
            $db->escape(3) === '3' &&
            $db->escape(1.5) === '1.5' &&
            $db->escape(true) === '1' &&
            $db->escape("it's") === "'it''s'" &&
            $db->escape("a\0b", true) === "x'610062'" &&
            $nullByte,
        'escape renders SQL literals',
    );

    $db->enableQueryLog();
    await $db->select(Sql::raw('SELECT 9'));
    $fresh = await $db->pretend(async $_ ==> {
        await $db->select(
            Sql::raw('SELECT body FROM notes WHERE body = ')
                ->then(Sql::value("it's"))
                ->then(Sql::raw(" AND '?' = '?'")),
        );
    });
    $raw = $db->getRawQueryLog();
    $db->flushQueryLog();
    $db->disableQueryLog();
    $real = await $db->pretend(async $connection ==> {
        $count = await $connection->withoutPretending(
            () ==> $connection->scalar(Sql::raw('SELECT COUNT(*) FROM notes')),
        );
        invariant($connection->pretending(), 'Pretending resumes');
        invariant((int)$count === 1, 'withoutPretending runs the query');
    });
    invariant(
        C\count($fresh) === 1 &&
            C\count($raw) === 1 &&
            $raw[0]['raw_query'] === 'SELECT 9' &&
            $real === vec[],
        'A fresh query log is isolated and restored',
    );
    $sub = await $db->pretend(async $_ ==> {
        await $db->select(
            Sql::raw('SELECT body FROM notes WHERE body = ')
                ->then(Sql::value("it's")),
        );
    });
    invariant(C\count($sub) === 1 && !$db->logging(), 'Logging is restored');
    $db->enableQueryLog();
    await $db->select(
        Sql::raw('SELECT body FROM notes WHERE body = ')
            ->then(Sql::value("it's")),
    );
    $inner = $db->getRawQueryLog();
    $db->flushQueryLog();
    $db->disableQueryLog();
    invariant(
        $inner[0]['raw_query'] ===
            "SELECT body FROM notes WHERE body = 'it''s'",
        'Raw query log substitutes bindings',
    );
}

async function validator_presence_checks(Connection $db): Awaitable<void> {
    await $db->statement(
        Sql::raw('CREATE TABLE accounts (id INTEGER PRIMARY KEY, email TEXT)'),
    );
    await $db->statement(Sql::raw(
        "INSERT INTO accounts (id, email) VALUES (1, 'a@x.test'), (2, 'b@x.test')",
    ));
    $validator = new \Illuminate\Validation\Validator(null, dict[]);
    $exists =
        await $validator->validateExists($db, 'accounts', 'email', 'a@x.test');
    $missing =
        await $validator->validateExists($db, 'accounts', 'email', 'z@x.test');
    $all =
        await $validator->validateExists($db, 'accounts', 'id', vec[1, 2, 2]);
    $partial =
        await $validator->validateExists($db, 'accounts', 'id', vec[1, 3]);
    $nested =
        await $validator->validateExists($db, 'accounts', 'id', vec[vec[1]]);
    $taken =
        await $validator->validateUnique($db, 'accounts', 'email', 'a@x.test');
    $ignored = await $validator->validateUnique(
        $db,
        'accounts',
        'email',
        'a@x.test',
        1,
    );
    $free = await $validator->validateUnique(
        $db,
        'accounts',
        'email',
        'c@x.test',
        null,
        'id',
    );
    invariant(
        $exists &&
            !$missing &&
            $all &&
            !$partial &&
            !$nested &&
            !$taken &&
            $ignored &&
            $free,
        'Exists and unique checks query the table',
    );
}

async function connection_transactions(Connection $db): Awaitable<void> {
    $durations = new Ref(vec<bool>[]);
    $db->whenTransactionRunsLongerThan(-1, ($connection, $committed, $ms) ==> {
        invariant(
            $connection === $db && $ms >= 0.0,
            'Duration handlers get the connection and time',
        );
        $durations->value[] = $committed;
    });
    $db->whenTransactionRunsLongerThan(60000, ($_, $_, $_) ==> {
        $durations->value[] = false;
    });
    await $db->transaction(async $_ ==> {});
    try {
        await $db->transaction(async $_ ==> {
            throw new \DomainException('roll back');
        });
    } catch (\DomainException $_) {
    }
    invariant(
        $durations->value === vec[true, false],
        'Transaction duration handlers see commits and rollbacks',
    );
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
