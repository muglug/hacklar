namespace HackCompat;

use namespace HH\Lib\SQL;
<<\Hakana\SpecialTypes\LiteralString>>
type SqlLiteral = SQL\QueryFormatString;

case type Scalar = int | float | string | null;

// Laravel's whereKey() argument: one key, or a list of keys compared with
// IN.
case type ModelKeys = Scalar | vec<Scalar>;

type RawRow = dict<string, mixed>;
type QueryResult = shape('rows' => vec<\HackCompat\RawRow>, 'affected' => int);

// Keep published migration IDs and their SQL stable. MySQL implicitly commits
// DDL, so its statements must be restartable after a process interruption.
// A manifest migration: its ID, the statements that apply it, those that
// reverse it, and an optional check that may skip it (Laravel's shouldRun).
type Migration = shape(
    'id' => string,
    'statements' => vec<\Hacklar\Sql>,
    ?'down' => vec<\Hacklar\Sql>,
    ?'should_run' => (function(): bool),
);

type Handler = (function(
    \Illuminate\Http\Request,
): Awaitable<\Illuminate\Http\Response>);
type Middleware = (function(
    \Illuminate\Http\Request,
    \HackCompat\Handler,
): Awaitable<\Illuminate\Http\Response>);

case type MiddlewareEntry = Middleware | \Hacklar\TerminableMiddleware;
