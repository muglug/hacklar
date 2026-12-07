namespace Hacklar;

use namespace HH\Lib\{C, Regex, Str, Vec};
type DiskFactory = (function(
    \Hacklar\Filesystem\FilesystemManager,
): \Hacklar\StorageDisk);
