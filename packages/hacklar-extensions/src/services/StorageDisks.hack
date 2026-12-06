namespace Hacklar;

use namespace HH\Lib\{C, Regex, Str, Vec};
type DiskFactory = (function(
    \Illuminate\Filesystem\FilesystemManager,
): \Hacklar\StorageDisk);
