namespace Hacklar;

use namespace HH\Lib\{C, File, IO, Regex, Str, Vec};
// The application owns the root and its directories. Reject symlinks in parent paths.
final class StoragePathError extends \InvalidArgumentException {}
