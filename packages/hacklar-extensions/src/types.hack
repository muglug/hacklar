namespace Hacklar;

use namespace HH\Lib\SQL;
<<\Hakana\SpecialTypes\LiteralString>>
type SqlLiteral = SQL\QueryFormatString;

case type Scalar = int | float | string | null;

type RawRow = dict<string, mixed>;
type QueryResult = shape('rows' => vec<\Hacklar\RawRow>, 'affected' => int);

type Page<TRow> = shape(
    'data' => vec<TRow>,
    'page' => int,
    'per_page' => int,
    'total' => int,
    'last_page' => int,
);

// Keep published migration IDs and their SQL stable. MySQL implicitly commits
// DDL, so its statements must be restartable after a process interruption.
type Migration = shape('id' => string, 'statements' => vec<\Hacklar\Sql>);

type Handler = (function(
    \Hacklar\Http\Request,
): Awaitable<\Hacklar\Http\Response>);
type Middleware = (function(
    \Hacklar\Http\Request,
    \Hacklar\Handler,
): Awaitable<\Hacklar\Http\Response>);

case type MiddlewareEntry = Middleware | TerminableMiddleware;
