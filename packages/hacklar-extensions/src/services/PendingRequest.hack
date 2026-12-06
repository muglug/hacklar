namespace Hacklar;

use namespace HH\Lib\{C, Math, Regex, Str, Vec};
type HttpPart = shape(
    'name' => string,
    'contents' => string,
    ?'filename' => string,
    ?'type' => string,
);
