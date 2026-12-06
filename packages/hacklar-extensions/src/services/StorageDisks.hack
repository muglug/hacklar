namespace Lara;

use namespace HH\Lib\{C, Regex, Str, Vec};
type DiskFactory = (function(
    \Illuminate\Filesystem\FilesystemManager,
): \Lara\StorageDisk);
