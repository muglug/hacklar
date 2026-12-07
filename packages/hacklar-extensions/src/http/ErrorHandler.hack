namespace Hacklar;

use namespace HH\Lib\Str;
use type Facebook\XHP\HTML\{h1, main, p};
type ErrorRenderer = (function(
    \Illuminate\Http\Request,
    \Throwable,
): ?\Illuminate\Http\Response);
type AsyncErrorRenderer = (function(
    \Illuminate\Http\Request,
    \Throwable,
    int,
): Awaitable<?\Illuminate\Http\Response>);
type ErrorReporter = (function(\Illuminate\Http\Request, \Throwable): void);
