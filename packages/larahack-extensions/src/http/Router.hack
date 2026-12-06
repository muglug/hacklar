namespace Lara;

use namespace HH\Lib\{C, Regex, Str, Vec};
type RouteInfo = shape('method' => string, 'path' => string, 'name' => ?string);
