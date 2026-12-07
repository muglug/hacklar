namespace HackCompat;

use namespace HH\Lib\SQL;
<<\Hakana\SpecialTypes\LiteralString>>
type SqlLiteral = SQL\QueryFormatString;

case type Scalar = int | float | string | null;

type RawRow = dict<string, mixed>;
type QueryResult = shape('rows' => vec<\HackCompat\RawRow>, 'affected' => int);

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
    \Illuminate\Http\Request,
): Awaitable<\Illuminate\Http\Response>);
type Middleware = (function(
    \Illuminate\Http\Request,
    \HackCompat\Handler,
): Awaitable<\Illuminate\Http\Response>);

case type MiddlewareEntry = Middleware | \Hacklar\TerminableMiddleware;
