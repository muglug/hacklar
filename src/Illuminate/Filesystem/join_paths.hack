namespace Illuminate\Filesystem;

use namespace HH\Lib\Str;

// A path segment as join_paths takes it: Laravel documents strings but
// joins any value PHP casts to one.
case type JoinPathsSegment = null | bool | int | string | \StringishObject;

/**
 * Laravel's Illuminate\Filesystem\join_paths: join the given paths
 * together. As PHP's empty() and string cast, null, false, '' and 0 are
 * dropped ('0' is kept), true is '1' and objects are their __toString().
 * Only the Unix separator is used.
 */
/* HAKANA_IGNORE[UnusedFunction] Laravel API. */
function join_paths(
    JoinPathsSegment $basePath,
    JoinPathsSegment ...$paths
): string {
    // PHP's (string) cast.
    $string = (JoinPathsSegment $value): string ==> {
        if ($value is null || $value === false) {
            return '';
        }
        if ($value === true) {
            return '1';
        }
        if ($value is \StringishObject) {
            return $value->__toString();
        }
        return (string)$value;
    };

    $segments = vec[];
    foreach ($paths as $path) {
        // PHP's empty($path) && $path !== '0'.
        if ($path is null || $path === false || $path === 0 || $path === '') {
            continue;
        }
        $segments[] = '/'.Str\trim_left($string($path), '/');
    }

    return $string($basePath).Str\join($segments, '');
}
