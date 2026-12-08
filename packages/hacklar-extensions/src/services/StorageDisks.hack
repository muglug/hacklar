namespace Hacklar;

use namespace HH\Lib\{C, Regex, Str, Vec};
type DiskFactory = (function(
    \Illuminate\Filesystem\FilesystemManager,
): \Illuminate\Contracts\Filesystem\Filesystem);
