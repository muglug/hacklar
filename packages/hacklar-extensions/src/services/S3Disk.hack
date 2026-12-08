namespace Hacklar;

use namespace HH\Lib\{File, IO, OS, Regex, Str, Vec};
type FileMetadata = shape('size' => int, 'modified' => int, 'type' => string);
