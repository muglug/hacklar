namespace Illuminate\Routing;

use namespace HH\Lib\{Regex, Str};

case type RouteUriInput = string | RouteUri;

final class RouteUri {
    public function __construct(
        public string $uri,
        public dict<string, ?string> $bindingFields = dict[],
    ) {}

    public static function parse(string $uri): RouteUri {
        $segments = Str\split($uri, '/');
        $fields = dict[];
        foreach ($segments as $index => $segment) {
            $binding = Regex\first_match(
                $segment,
                re'/^\{(?<parameter>\w+):(?<field>\w+)(?<optional>\??)\}$/D',
            );
            if ($binding is null) continue;

            $parameter = $binding['parameter'];
            $fields[$parameter] = $binding['field'];
            $segments[$index] = '{'.$parameter.$binding['optional'].'}';
        }
        return new self(Str\join($segments, '/'), $fields);
    }
}
