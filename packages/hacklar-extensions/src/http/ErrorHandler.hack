namespace Hacklar;

use namespace HH\Lib\Str;
use type Facebook\XHP\HTML\{h1, main, p};
type ErrorRenderer = (function(
    \Hacklar\Http\Request,
    \Throwable,
): ?\Hacklar\Http\Response);
type AsyncErrorRenderer = (function(
    \Hacklar\Http\Request,
    \Throwable,
    int,
): Awaitable<?\Hacklar\Http\Response>);
type ErrorReporter = (function(\Hacklar\Http\Request, \Throwable): void);
