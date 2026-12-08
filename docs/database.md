# Database connections and SQL

## Connections and transactions

MySQL uses `AsyncMysqlClient::connect` and `AsyncMysqlConnection::queryAsync`. Each statement builds a native query tree with typed value and identifier placeholders. SQLite prepares and executes statements on a request-local PDO connection. Its query API is awaitable, and PDO executes each statement synchronously on the request thread. File-backed SQLite and `:memory:` both retain connection state between statements.

Each `Illuminate\Database\Connection` serializes its connection's commands. A transaction holds its queue position through commit or rollback. The supplied `$tx` and ordinary calls on the same connection join the current asynchronous transaction scope. Nested transactions use savepoints. Only an exception escaping the callback causes rollback; caught statement errors may be followed by a commit. The second transaction argument is the number of attempts for concurrency errors. Scoped executors expire when the callback returns. Await `close()` in a `finally` block to release the connection. SQLite yields while waiting for a lock on a standalone statement or transaction boundary (up to 60 seconds). A busy statement inside a managed transaction rolls back through the usual transaction error path.

The MySQL driver follows HHVM's native async connection and query APIs. [HHVM asynchronous extensions](https://docs.hhvm.com/hack/asynchronous-operations/extensions/)

Use `Transaction::savepoint` for an isolated nested unit of work. Pass its inner transaction to queries. A rollback discards its writes and after-commit callbacks.

## Raw SQL

The query builder renders predicates as checked MySQL format strings and SQLite prepared statements. Use `Sql::raw` for literal SQL syntax, `Sql::identifier` for identifiers and `Sql::value` for data. MySQL's native format parser expects data, including quoted string literals, to come through value placeholders.

## Read replicas

Register named primary and replica connections with `Connections::add`. In the example, `DB_READ_HOSTS` takes a comma-separated list of MySQL replica hosts. For SQLite, `DB_READ_DATABASE` names a separately maintained read database. Model and report queries use the reader. Transactions and raw execute calls use the primary. After a write, the default connection reads from the primary for the rest of the request. Set `DB_STICKY=0` to keep using the replica outside transactions. Session and account checks always use the primary.

## Reports

Use `SelectQuery` for reports with joins, grouping, `HAVING`, or unions. Selections and predicates are composed from the same checked SQL fragments as model queries.

## Aggregates and JSON columns

Model queries offer typed `min`, `max`, `sum`, `average`, `countDistinct`, and `numericStats`. Add `stats: true` to a has-many relation for a generated summary over a set of parents. JSON query methods accept a typed string column and a path vector of object keys or array indexes. Use `whereJsonEq`, `whereJsonIn`, `whereJsonContainsKey`, `whereJsonContains`, `whereJsonLength`, `pluckJson`, or `orderByJson`. Offset pagination supports JSON ordering. Cursor pagination uses ordinary columns.

[Back to the documentation index](README.md)
