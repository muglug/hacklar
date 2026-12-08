namespace Illuminate\View;

use namespace HH\Lib\Str;

final class ViewName {
    // Normalize the given view name.
    public static function normalize(string $name): string {
        $delimiter = ViewFinderInterface::HINT_PATH_DELIMITER;

        if (!Str\contains($name, $delimiter)) {
            return Str\replace($name, '/', '.');
        }

        // Like PHP's list() over explode(), only the first two segments count.
        $segments = Str\split($name, $delimiter);
        $namespace = $segments[0];
        $name = $segments[1];

        return $namespace.$delimiter.Str\replace($name, '/', '.');
    }
}
